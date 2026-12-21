import AppKit

final class SolveLibraryView: RangeOverlay {
    var beforeLoad: (@escaping (Bool) -> Void) -> Void = { $0(true) }
    private let cache: SolveCache
    private var entries: [SavedSolve]
    private let studies: [HandStudy]
    private let onOpen: (SavedSolve) throws -> Void
    private let onStudy: (HandStudy) throws -> Void
    private let onGTO: (Int) throws -> Void
    private let rows = SidebarStack()
    private let table = NSPopUpButton()
    private let phase = NSSegmentedControl(labels: ["Preflop", "Postflop"], trackingMode: .selectOne, target: nil, action: nil)
    private var commands = [() throws -> Void]()
    init(cache: SolveCache, entries: [SavedSolve], studies: [HandStudy], players: Int, postflop: Bool, stakes: String,
         onGTO: @escaping (Int) throws -> Void,
         onStudy: @escaping (HandStudy) throws -> Void, onOpen: @escaping (SavedSolve) throws -> Void) {
        self.cache = cache; self.entries = entries; self.studies = studies
        self.onOpen = onOpen; self.onStudy = onStudy; self.onGTO = onGTO
        super.init(title: "Load solve")
        for count in stride(from: 9, through: 2, by: -1) {
            table.addItem(withTitle: count == 2 ? "Heads-up" : "\(count)-max"); table.lastItem?.tag = count
        }
        table.selectItem(withTag: players); table.target = self; table.action = #selector(reload)
        phase.selectedSegment = postflop ? 1 : 0; phase.target = self; phase.action = #selector(reload)
        let selectors = NSStackView(views: [table, phase]); selectors.spacing = 12; panel.addArrangedSubview(selectors)
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true
        scroll.widthAnchor.constraint(equalToConstant: 412).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 370).isActive = true
        rows.orientation = .vertical; rows.alignment = .leading; rows.spacing = 14
        scroll.documentView = rows; rows.translatesAutoresizingMaskIntoConstraints = false
        rows.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
        panel.addArrangedSubview(scroll)
        let tools = NSStackView(views: [NSButton(title: "Import solve…", target: self, action: #selector(importSolve)), NSButton(title: "Close", target: self, action: #selector(dismiss))])
        tools.spacing = 10; panel.addArrangedSubview(message); panel.addArrangedSubview(tools)
        gtoStakes = stakes; reload()
    }
    private var gtoStakes = "NL50"
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    private func add(_ name: String, detail: String = "", action: @escaping () throws -> Void) {
        let title = NSTextField(wrappingLabelWithString: name); title.font = .systemFont(ofSize: 13, weight: .medium)
        let subtitle = NSTextField(wrappingLabelWithString: detail); subtitle.font = .systemFont(ofSize: 11); subtitle.textColor = .secondaryLabelColor; subtitle.isHidden = detail.isEmpty
        let text = NSStackView(views: [title, subtitle]); text.orientation = .vertical; text.alignment = .leading; text.spacing = 4
        let button = NSButton(title: "Load", target: self, action: #selector(loadItem(_:))); button.tag = commands.count
        commands.append(action)
        let row = NSStackView(views: [text, button]); row.spacing = 12
        rows.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
    }
    @objc private func reload() {
        for view in rows.arrangedSubviews { rows.removeArrangedSubview(view); view.removeFromSuperview() }
        commands = []; message.stringValue = ""
        let players = table.selectedItem?.tag ?? 6
        if phase.selectedSegment == 0 {
            if gtoStakes == "Unraked" { add("Manual · Unraked") { try self.onGTO(players) } }
            else if gtoStakes == "NL50" || players == 6 { add("GTO · \(gtoStakes)") { try self.onGTO(players) } }
        }
        for study in studies where study.players == players && (study.streets.isEmpty == (phase.selectedSegment == 0)) {
            let seats = study.handoff.map { "\($0.oopSeat) vs \($0.ipSeat)" } ?? ""
            let locked = (try? study.activeLine().contains { $0.input.isLocked }) == true
            add(study.name, detail: locked ? seats + " · Node locked" : seats) { try self.onStudy(study) }
        }
        if phase.selectedSegment == 1 {
            let referenced = Set(studies.flatMap { $0.streets.map { $0.solveID } })
            let parents = Set(entries.compactMap { $0.manifest.parentID })
            for entry in entries where !referenced.contains(entry.id) && !parents.contains(entry.id) {
                let seats = Set(entry.manifest.input.actionHistory.filter { $0.street == "Preflop" }.map { $0.seat })
                let count = max(2, seats.count)
                guard count == players else { continue }
                let input = entry.manifest.input
                add(input.board.map(cardDisplay).joined(separator: " "), detail: "\(input.oopSeat) vs \(input.ipSeat)" + (input.isLocked ? " · Node locked" : "")) { try self.onOpen(entry) }
            }
        }
        if commands.isEmpty { rows.addArrangedSubview(NSTextField(labelWithString: "No saved solves")) }
    }
    @objc private func loadItem(_ sender: NSButton) {
        guard commands.indices.contains(sender.tag) else { return }
        let load = commands[sender.tag]
        let confirm = phase.selectedSegment == 1 ? beforeLoad : { $0(true) }
        confirm { [weak self] allowed in
            guard let self, allowed else { return }
            do { try load(); self.dismiss() }
            catch { self.message.stringValue = String(describing: error); self.message.textColor = .systemOrange }
        }
    }
    @objc private func importSolve() {
        guard let window = window else { return }
        let picker = NSOpenPanel(); picker.canChooseFiles = false; picker.canChooseDirectories = true
        picker.beginSheetModal(for: window) { [weak self] response in
            guard let self = self, response == .OK, let output = picker.url else { return }
            do { try self.cache.importSolve(output); self.entries = try self.cache.entries(); self.reload() }
            catch { self.message.stringValue = String(describing: error) }
        }
    }
}

// Category selection filters reusable source decisions; it never constrains the destination seat.
final class RangePresetPicker: RangeOverlay, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    enum Field: String {
        case name, position, rake, players, created

        func display(_ value: String) -> String {
            guard self == .players else { return value }
            return value == "2" ? "Heads-up" : "\(value)-max"
        }
    }

    final class Category {
        let title: String
        let filters: [Field: String]
        var children: [Category] = []
        var rake: String? { filters[.rake] }
        var players: Int? { filters[.players].flatMap { Int($0) } }
        var position: String? { filters[.position] }

        init(_ title: String, filters: [Field: String] = [:]) {
            self.title = title
            self.filters = filters
        }

        @discardableResult func add(_ field: Field, _ value: String) -> Category {
            if let child = children.first(where: { $0.filters[field] == value }) { return child }
            var path = filters
            path[field] = value
            let child = Category(field.display(value), filters: path)
            children.append(child)
            return child
        }
    }
    struct Entry {
        let id: String
        let name: String
        let scope: PreflopRangeScope
        let profile: PreflopRangeProfile?
        let key: String?
        let scenario: String?
        var decisionTags: PreflopRangeDecisionTags? { key.flatMap { profile?.decisionTags(for: $0) } }
        var createdAt: Date? { profile?.createdAt }

        func value(_ field: Field) -> String {
            switch field {
            case .name: return name
            case .position: return scope.position
            case .rake: return scope.stakes
            case .players: return String(scope.players)
            case .created: return createdAt.map { RangePresetPicker.dateFormat.string(from: $0) } ?? "—"
            }
        }
    }
    let categories = NSOutlineView(), ranges = NSTableView()
    let selectedName = NSTextField(wrappingLabelWithString: "")
    private(set) var roots: [Category] = []
    private(set) var entries: [Entry] = []
    private(set) var visibleEntries: [Entry] = []
    private(set) var filters: [Field: NSPopUpButton] = [:]
    private var syncingCategory = false
    private static let filterFields: [Field] = [.rake, .players, .position]
    private static let rakeOptions = ["NL50", "NL500", "Unraked"]
    private let makePreflop: (Int, String) throws -> Preflop
    private let apply: ([String:[Double]], String, PreflopRangeProfile?, String?) throws -> Void
    private let load = NSButton(title: "Load", target: nil, action: nil)
    private let showDefaults = NSButton(checkboxWithTitle: "Show default ranges", target: nil, action: nil)
    private var selectedEntry: Entry?
    private var mixes = [String:[Double]]()
    private static let dateFormat: DateFormatter = { let value=DateFormatter(); value.dateStyle = .short; value.timeStyle = .none; return value }()
    init(players: Int, stakes: String = "NL50", position: String? = nil,
         profiles: [PreflopRangeProfile], makePreflop: @escaping (Int, String) throws -> Preflop,
         apply: @escaping ([String:[Double]], String, PreflopRangeProfile?, String?) throws -> Void) {
        self.makePreflop=makePreflop; self.apply=apply
        super.init(title: "Load range", width: 1044)
        let tableSizes = Array((2...9).reversed())
        roots = [Category("All ranges")]
        for rake in Self.rakeOptions {
            let root = Category(rake, filters: [.rake: rake])
            for count in tableSizes {
                let table = root.add(.players, String(count))
                let seats = Preflop.seats(for: count)
                for (seatIndex, position) in seats.enumerated() {
                    table.add(.position, position)
                    if rake == "NL500" && count != 6 { continue }
                    let scope=PreflopRangeScope(players: count,position: position,stakes: rake)
                    func addDefault(_ scenario: String) {
                        entries.append(Entry(id: "\(rake)/\(count)/\(position)/\(scenario)",
                                             name: rake == "Unraked" ? "Blank range" : "GTO · \(scenario)",
                                             scope: scope, profile: nil, key: nil, scenario: scenario))
                    }
                    if rake == "Unraked" {
                        addDefault("Manual")
                    } else {
                        if seatIndex < count - 1 { addDefault("Opening decision") }
                        if seatIndex > 0 { addDefault("Facing a raise") }
                        if seatIndex < count - 1 { addDefault("Facing a reraise") }
                    }
                }
            }
            roots.append(root)
        }
        for profile in profiles {
            for key in profile.decisions.keys.sorted() {
                entries.append(Entry(id: profile.id.uuidString+"/"+key, name: profile.name + (key.isEmpty ? "" : " · "+key.replacingOccurrences(of: "_",with: " ")),
                                     scope: profile.scope, profile: profile, key: key, scenario: nil))
            }
        }
        let categoryColumn=NSTableColumn(identifier: .init("category")); categoryColumn.width=211
        categories.addTableColumn(categoryColumn); categories.outlineTableColumn=categoryColumn
        categories.headerView=nil; categories.rowHeight=27; categories.indentationPerLevel=16
        categories.style = .sourceList; categories.backgroundColor = .clear
        categories.dataSource=self; categories.delegate=self
        categories.setAccessibilityLabel("Range categories")
        let columns: [(Field, String, CGFloat)] = [
            (.name, "Name", 405), (.position, "Position", 88), (.rake, "Rake", 75),
            (.players, "Table", 86), (.created, "Created", 90)
        ]
        for (field, title, width) in columns {
            let column=NSTableColumn(identifier: .init(field.rawValue)); column.title=title; column.width=width; column.minWidth=48
            column.sortDescriptorPrototype=NSSortDescriptor(key: field.rawValue,ascending: field != .created)
            ranges.addTableColumn(column)
        }
        ranges.rowHeight=29; ranges.usesAlternatingRowBackgroundColors=true
        ranges.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        ranges.dataSource=self; ranges.delegate=self; ranges.target=self; ranges.doubleAction = #selector(commit)
        ranges.setAccessibilityLabel("Ranges")
        ranges.sortDescriptors=[NSSortDescriptor(key: "name",ascending: true)]
        func scroll(_ view: NSView, width: CGFloat, height: CGFloat) -> NSScrollView {
            let scroll=NSScrollView(); scroll.hasVerticalScroller=true; scroll.hasHorizontalScroller=true; scroll.autohidesScrollers=true
            scroll.drawsBackground=false; scroll.borderType = .lineBorder; scroll.documentView=view
            scroll.widthAnchor.constraint(equalToConstant: width).isActive=true
            scroll.heightAnchor.constraint(equalToConstant: height).isActive=true
            return scroll
        }
        let allSeats = Preflop.seats(for: 9)
        let filterRow = NSStackView()
        filterRow.spacing = 10
        let options: [(Field, String, [String])] = [
            (.rake, "Rake", Self.rakeOptions), (.players, "Table", tableSizes.map { String($0) }),
            (.position, "Position", allSeats)
        ]
        for (field, title, values) in options {
            let popup = NSPopUpButton()
            popup.setAccessibilityLabel(title)
            popup.target = self; popup.action = #selector(filtersChanged)
            filters[field] = popup
            setOptions(values, for: field)
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11); label.textColor = .secondaryLabelColor
            let group = NSStackView(views: [label, popup])
            group.orientation = .vertical; group.alignment = .leading; group.spacing = 2
            filterRow.addArrangedSubview(group)
        }
        selectedName.font = .systemFont(ofSize: 13, weight: .medium)
        selectedName.isSelectable = true
        let results = NSStackView(views: [filterRow, scroll(ranges, width: 764, height: 345), selectedName])
        results.orientation = .vertical; results.alignment = .leading; results.spacing = 8
        NSLayoutConstraint.activate([
            selectedName.widthAnchor.constraint(equalToConstant: 764),
            selectedName.heightAnchor.constraint(equalToConstant: 36)
        ])
        let panes=NSStackView(views: [scroll(categories, width: 216, height: 440), results])
        panes.spacing=16; panes.alignment = .top
        panel.addArrangedSubview(panes)
        showDefaults.target = self; showDefaults.action = #selector(reloadEntries)
        panel.addArrangedSubview(showDefaults)
        load.target=self; load.action = #selector(commit); _ = buttons(apply: load)
        categories.reloadData()
        selectFilter(.rake, stakes)
        selectFilter(.players, String(players))
        updateSeatOptions()
        selectFilter(.position, position)
        filtersChanged()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? Category)?.children.count ?? roots.count }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? Category)?.children[index] ?? roots[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !(item as! Category).children.isEmpty }
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? { cell((item as! Category).title) }
    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !syncingCategory else { return }
        let category = categories.item(atRow: categories.selectedRow) as? Category
        selectFilter(.players, category?.filters[.players])
        updateSeatOptions()
        for field in Self.filterFields where field != .players { selectFilter(field, category?.filters[field]) }
        reloadEntries()
    }
    private func setOptions(_ values: [String], for field: Field) {
        guard let popup = filters[field] else { return }
        let titles = ["Any"] + values.map(field.display)
        guard popup.itemTitles != titles else { return }
        let selected = popup.selectedItem?.representedObject as? String
        popup.removeAllItems()
        popup.addItem(withTitle: "Any")
        for value in values {
            popup.addItem(withTitle: field.display(value))
            popup.lastItem?.representedObject = value
        }
        selectFilter(field, selected)
    }
    private func updateSeatOptions() {
        let players = (filters[.players]?.selectedItem?.representedObject as? String).flatMap { Int($0) }
        let seats = Preflop.seats(for: players ?? 9)
        setOptions(seats, for: .position)
    }
    private func selectFilter(_ field: Field, _ value: String?) {
        guard let popup = filters[field] else { return }
        let index = popup.itemArray.firstIndex { ($0.representedObject as? String) == value }
        popup.selectItem(at: index ?? 0)
    }
    private var activeFilters: [Field: String] {
        filters.compactMapValues { $0.selectedItem?.representedObject as? String }
    }
    @objc private func filtersChanged() {
        updateSeatOptions()
        syncingCategory = true
        let activeFilters = self.activeFilters
        var category = roots[0]
        var children = roots
        for field in Self.filterFields {
            guard let filter = activeFilters[field],
                  let child = children.first(where: { $0.filters[field] == filter }) else { break }
            category = child
            children = child.children
            if !children.isEmpty { categories.expandItem(child) }
        }
        let row = categories.row(forItem: category)
        if row >= 0 && category.filters == activeFilters {
            categories.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            categories.scrollRowToVisible(row)
        } else {
            categories.deselectAll(nil)
        }
        syncingCategory = false
        reloadEntries()
    }
    private func cell(_ text: String) -> NSView {
        let label=NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 12)
        label.lineBreakMode = .byTruncatingTail; label.toolTip=text
        return label
    }
    func numberOfRows(in tableView: NSTableView) -> Int { visibleEntries.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard visibleEntries.indices.contains(row),
              let field = tableColumn.flatMap({ Field(rawValue: $0.identifier.rawValue) }) else { return nil }
        return cell(field.display(visibleEntries[row].value(field)))
    }
    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) { reloadEntries() }
    func tableViewSelectionDidChange(_ notification: Notification) { prepareSelection() }
    @objc private func reloadEntries() {
        let selectedID=selectedEntry?.id
        let includeDefaults = showDefaults.state == .on
        let activeFilters = self.activeFilters
        visibleEntries=entries.filter { entry in
            (includeDefaults || entry.profile != nil) &&
            activeFilters.allSatisfy { field, value in entry.value(field) == value }
        }
        visibleEntries.sort { a,b in
            for descriptor in ranges.sortDescriptors {
                let result: ComparisonResult
                switch descriptor.key {
                case "players": result=a.scope.players == b.scope.players ? .orderedSame : (a.scope.players < b.scope.players ? .orderedAscending : .orderedDescending)
                case "position":
                    let aa=Preflop.seats(for: a.scope.players).firstIndex(of: a.scope.position) ?? 0
                    let bb=Preflop.seats(for: b.scope.players).firstIndex(of: b.scope.position) ?? 0
                    result=aa == bb ? a.scope.position.localizedStandardCompare(b.scope.position) : (aa < bb ? .orderedAscending : .orderedDescending)
                case "created": result=(a.createdAt ?? .distantPast).compare(b.createdAt ?? .distantPast)
                default:
                    let field = descriptor.key.flatMap(Field.init(rawValue:)) ?? .name
                    result = a.value(field).localizedStandardCompare(b.value(field))
                }
                if result != .orderedSame { return descriptor.ascending ? result == .orderedAscending : result == .orderedDescending }
            }
            return a.id < b.id
        }
        ranges.reloadData()
        if let id=selectedID, let index=visibleEntries.firstIndex(where: { $0.id == id }) { ranges.selectRowIndexes(IndexSet(integer: index),byExtendingSelection: false) }
        else { ranges.deselectAll(nil) }
        prepareSelection()
    }
    private func prepareSelection() {
        mixes=[:]; selectedEntry=nil; message.stringValue=""; load.isEnabled=false
        selectedName.stringValue = ""
        selectedName.toolTip = nil
        if visibleEntries.isEmpty {
            message.stringValue = showDefaults.state == .on ? "No ranges in this category" : "No saved ranges in this category"
        }
        guard visibleEntries.indices.contains(ranges.selectedRow) else { return }
        let entry=visibleEntries[ranges.selectedRow]; selectedEntry=entry
        selectedName.stringValue = entry.profile?.name ?? entry.name
        selectedName.toolTip = entry.name
        do {
            if let profile=entry.profile, let key=entry.key { mixes=profile.decisions[key] ?? [:] }
            else if entry.scope.stakes == "Unraked" { mixes=Dictionary(uniqueKeysWithValues: hands.map { ($0,[1.0,0,0,0]) }) }
            else {
                let pre=try makePreflop(entry.scope.players,entry.scope.stakes)
                func raise() throws {
                    guard let action=try pre.currentChart()?.actions.first(where: { $0.lowercased().hasPrefix("raise") || $0.lowercased().contains("all-in") }) else { throw Failure("No stored raise for this line") }
                    try pre.advance(action)
                }
                if entry.scenario == "Facing a raise" { try raise() }
                while pre.actor != entry.scope.position && !pre.finished { try pre.advance("Fold") }
                if entry.scenario == "Facing a reraise" {
                    try raise(); try raise()
                    while pre.actor != entry.scope.position && !pre.finished { try pre.advance("Fold") }
                }
                guard pre.actor == entry.scope.position, let chart=try pre.currentChart() else { throw Failure("No chart for this player") }
                mixes=PreflopRangeProfile.mixes(from: chart,legal: pre.editableActions)
            }
            load.isEnabled = !mixes.isEmpty
        } catch { mixes=[:]; message.stringValue=String(describing: error) }
    }
    @objc func commit() {
        do {
            guard let entry=selectedEntry, !mixes.isEmpty else { throw Failure("Choose a range") }
            try apply(mixes,entry.profile?.name ?? entry.name,entry.profile,entry.key)
            dismissWithoutPrompt()
        } catch { message.stringValue=String(describing: error) }
    }
}

final class ActiveRangesEditor: RangeOverlay {
    private let player = NSPopUpButton()
    private let grid = Grid()
    private let weight = NSTextField(string: "100")
    private let hand = NSTextField(labelWithString: "AKs")
    private let sourceAction = NSPopUpButton()
    private var ranges: [String:[String:Double]]
    private let originalRanges: [String:[String:Double]]
    private var savedRanges = [String:[String:Double]]()
    private var reusableRanges = [String:[[String:Double]]]()
    private let savePresetButton = NSButton(title: "Save range",target: nil,action: nil)
    override var hasUnsavedChanges: Bool {
        if Double(weight.stringValue) != Double(displayedWeight) { return true }
        return ranges.keys.contains { !sameRange(ranges[$0] ?? [:], originalRanges[$0] ?? [:]) }
    }
    private func sameRange(_ a: [String:Double], _ b: [String:Double]) -> Bool {
        Set(a.keys).union(b.keys).allSatisfy { (a[$0] ?? 0) == (b[$0] ?? 0) }
    }
    private let players: Int
    private let profiles: [PreflopRangeProfile]
    private let stakes: String
    private let makePreflop: (Int, String) throws -> Preflop
    private let onSave: (String,[String:Double],String,PreflopRangeProfile?,String?,Int) throws -> Void
    private let pendingPresets: [String: StartingRangePresetDraft]
    var onApplyPresets: (([String: StartingRangePresetDraft]) -> Void)?
    var skipUnchangedApply = false
    private typealias Origin = StartingRangePresetDraft.Origin
    private var origins = [String:Origin]()
    private struct EditState: Equatable {
        let ranges: [String:[String:Double]]
        let origins: [String:Origin]
        let selection: Set<String>
        let focus: String
        let player: String
    }
    private let editHistory = RangeEditHistory<EditState>()
    private var displayedWeight = ""
    private var weightTarget: (seat: String, selection: Set<String>, focus: String)?
    override var canUndoRangeEdit: Bool { editHistory.canUndo }
    override var canRedoRangeEdit: Bool { editHistory.canRedo }
    private func editState() -> EditState {
        EditState(ranges: ranges, origins: origins, selection: grid.selectedHands, focus: grid.selected, player: player.titleOfSelectedItem ?? "")
    }
    private func performEdit(_ edit: () -> Void) {
        let before = editState(); edit(); let after = editState()
        if before.ranges != after.ranges || before.origins != after.origins { editHistory.record(before: before, after: after) }
        refresh()
    }
    private func restore(_ state: EditState) {
        ranges = state.ranges; origins = state.origins
        player.selectItem(withTitle: state.player); grid.selected = state.focus; grid.selectedHands = state.selection
        refresh()
    }
    override func undoRangeEdit() { if let state = editHistory.undo() { restore(state) } }
    override func redoRangeEdit() { if let state = editHistory.redo() { restore(state) } }
    private let onApply: ([String:[String:Double]]) throws -> Void
    init(ranges: [String:[String:Double]], pendingPresets: [String: StartingRangePresetDraft] = [:], showsLoadControls: Bool = true, players: Int, stakes: String = "NL50", profiles: [PreflopRangeProfile], makePreflop: @escaping (Int, String) throws -> Preflop,
         onSave: @escaping (String,[String:Double],String,PreflopRangeProfile?,String?,Int) throws -> Void, onApply: @escaping ([String:[String:Double]]) throws -> Void) {
        self.pendingPresets = pendingPresets.filter { seat, draft in
            ranges[seat]?.filter { $0.value != 0 } == draft.range.filter { $0.value != 0 }
        }
        origins = self.pendingPresets.compactMapValues(\.origin)
        self.ranges = ranges; self.originalRanges = ranges; self.players = players; self.stakes = stakes; self.profiles = profiles; self.makePreflop = makePreflop; self.onSave = onSave; self.onApply = onApply
        super.init(title: "Player ranges")
        player.addItems(withTitles: ranges.keys.sorted()); player.target = self; player.action = #selector(changePlayer)
        sourceAction.addItems(withTitles: ["Raise", "Call / Limp", "Continue"])
        savePresetButton.target=self; savePresetButton.action = #selector(savePreset)
        let load = NSButton(title: "Load range", target: self, action: #selector(loadPreset))
        let tools = NSStackView(views: showsLoadControls ? [player, sourceAction, savePresetButton, load] : [player, savePresetButton]); tools.spacing = 8; panel.addArrangedSubview(tools)
        grid.widthAnchor.constraint(equalToConstant: 412).isActive = true; grid.heightAnchor.constraint(equalToConstant: 412).isActive = true
        grid.allowsGroupSelection = true
        grid.onSelect = { [weak self] _ in self?.selectionChanged() }
        grid.onEdit = { [weak self] hand in self?.editSelection(reference: hand) }
        grid.onCycle = { [weak self] hand in
            guard let self = self, self.message.stringValue.isEmpty, let seat = self.player.titleOfSelectedItem else { return }
            let value = (self.ranges[seat]?[hand] ?? 0) > 0 ? 0.0 : 1.0
            self.performEdit { for selected in self.grid.selectedHands { self.ranges[seat]?[selected] = value } }
        }
        panel.addArrangedSubview(grid)
        weight.widthAnchor.constraint(equalToConstant: 65).isActive = true
        weight.target = self; weight.action = #selector(setWeight)
        let controls = NSStackView(views: [hand, weight, NSTextField(labelWithString: "%"), NSButton(title: "Set", target: self, action: #selector(setWeight))]); controls.spacing = 8; panel.addArrangedSubview(controls)
        weight.setAccessibilityLabel("Hand weight percentage")
        _ = buttons(apply: NSButton(title: "Apply", target: self, action: #selector(commit)))
        saveShortcut = { [weak self] in self?.savePreset() }
        loadShortcut = { [weak self] in self?.loadPreset() }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    @objc private func changePlayer() {
        selectionChanged()
        if message.stringValue.isEmpty { refresh() }
    }
    private func selectionChanged() {
        let nextSeat = player.titleOfSelectedItem, nextSelection = grid.selectedHands, nextFocus = grid.selected
        if let old = weightTarget, Double(weight.stringValue) != Double(displayedWeight) {
            player.selectItem(withTitle: old.seat); grid.selected = old.focus; grid.selectedHands = old.selection
            commitWeight()
            guard message.stringValue.isEmpty else { grid.cancelSelectionGesture(); window?.makeFirstResponder(weight); return }
            if let seat = nextSeat { player.selectItem(withTitle: seat) }
            grid.selected = nextFocus; grid.selectedHands = nextSelection
        }
        message.stringValue = ""
        showWeight()
    }
    private func needsPresetSave(for seat: String) -> Bool {
        let current = ranges[seat] ?? [:]
        return (pendingPresets[seat] != nil || !sameRange(current, originalRanges[seat] ?? [:])) &&
            !(savedRanges[seat].map { sameRange(current, $0) } ?? false) &&
            !(reusableRanges[seat] ?? []).contains { sameRange(current, $0) }
    }
    private func refresh() {
        let seat = player.titleOfSelectedItem ?? ""
        savePresetButton.isHidden = !needsPresetSave(for: seat)
        let values = ranges[seat] ?? [:]
        let frequencies = Dictionary(uniqueKeysWithValues: hands.map { ($0, [values[$0] ?? 0, 1 - (values[$0] ?? 0)]) })
        grid.chart = Chart(source: "", spot: Spot(id: "", position: seat, actions: []), note: "", actions: ["Included", "Unassigned"], frequencies: frequencies)
        showWeight()
    }
    private func groupWeight() -> Double {
        let values = ranges[player.titleOfSelectedItem ?? ""] ?? [:]
        let selection = grid.selectedHands.isEmpty ? [grid.selected] : grid.selectedHands
        let total = selection.reduce(0.0) { $0 + combinationCount($1) }
        return selection.reduce(0.0) { $0 + (values[$1] ?? 0) * combinationCount($1) } / max(1,total)
    }
    private func showWeight() {
        hand.stringValue = grid.selectedHands.isEmpty ? "" : (grid.selectedHands.count > 1 ? "Selection" : grid.selected)
        weight.isEnabled = !grid.selectedHands.isEmpty
        weight.stringValue = grid.selectedHands.isEmpty ? "" : String(format: "%.8g", groupWeight() * 100); displayedWeight = weight.stringValue
        if let seat = player.titleOfSelectedItem { weightTarget = (seat,grid.selectedHands,grid.selected) }
    }
    @objc private func setWeight() { commitWeight(force: true) }
    private func commitWeight(force: Bool = false) {
        guard !grid.selectedHands.isEmpty else { return }
        guard let seat = player.titleOfSelectedItem, let value = Double(weight.stringValue), value.isFinite, (0...100).contains(value) else { message.stringValue = "Enter 0–100%"; return }
        message.stringValue = ""
        guard force || Double(weight.stringValue) != Double(displayedWeight) else { return }
        performEdit { for selected in grid.selectedHands { ranges[seat]?[selected] = value / 100 } }
    }
    private func editSelection(reference: String) {
        guard message.stringValue.isEmpty, let content = superview, let seat = player.titleOfSelectedItem else { return }
        let selection = grid.selectedHands, value = groupWeight()
        let options = [(category: 3,label: "Include",enabled: true),(category: 0,label: "Unassigned",enabled: true)]
        RangeMixEditor(hand: reference, selection: selection, mix: [1-value,0,0,value], options: options) { [weak self] mix in
            guard let self = self else { return }
            self.performEdit { for hand in selection { self.ranges[seat]?[hand] = mix[3] } }
        }.present(in: content)
    }
    @objc private func loadPreset() {
        commitWeight()
        guard message.stringValue.isEmpty else { return }
        guard let content = superview, let seat = player.titleOfSelectedItem else { return }
        let category = sourceAction.indexOfSelectedItem
        RangePresetPicker(players: players, stakes: stakes, position: seat, profiles: profiles, makePreflop: makePreflop) { [weak self] mixes, name, profile, key in
            guard let self = self else { return }
            self.performEdit {
                self.origins[seat] = profile.flatMap { profile in key.map { Origin(profile: profile, key: $0, category: category) } }
                let range = mixes.mapValues { mix in category == 0 ? mix[3] : (category == 1 ? mix[1] + mix[2] : 1 - mix[0]) }
                self.ranges[seat] = range
                self.reusableRanges[seat, default: []].append(range)
            }
        }.present(in: content)
    }
    @objc private func savePreset() {
        commitWeight()
        guard message.stringValue.isEmpty, let seat = player.titleOfSelectedItem else { return }
        guard needsPresetSave(for: seat) else { return }
        presentPresetSave(for: seat) { _ in }
    }
    private func presentPresetSave(for seat: String, completion: @escaping (Bool) -> Void) {
        guard let content = superview, let range = ranges[seat] else { completion(false); return }
        var origin = origins[seat]
        if let source = origin {
            guard let editOriginal = chooseSavedRangeTarget(source.profile.name) else { completion(false); return }
            if !editOriginal { origin = nil }
        }
        let editor = RangeNameEditor(value: origin?.profile.name ?? "", title: "Save \(seat) range") { [weak self] name in
            guard let self = self else { throw Failure("Range editor closed") }
            try self.onSave(seat, range, name, origin?.profile, origin?.key, origin?.category ?? 0)
            self.savedRanges[seat] = range; self.refresh()
        }
        editor.onFinish = completion
        editor.present(in: content)
    }
    private func applyRanges() throws {
        try onApply(ranges)
        let pending = ranges.filter { needsPresetSave(for: $0.key) }
        onApplyPresets?(Dictionary(uniqueKeysWithValues: pending.map { seat, range in
            (seat, StartingRangePresetDraft(range: range, origin: origins[seat]))
        }))
        dismissWithoutPrompt()
    }
    private func confirmApply(completion: @escaping (Bool) -> Void) {
        if skipUnchangedApply && !hasUnsavedChanges { dismissWithoutPrompt(); completion(true); return }
        do { try applyRanges(); completion(true) }
        catch { message.stringValue = String(describing: error); completion(false) }
    }
    @objc private func commit() {
        commitWeight()
        guard message.stringValue.isEmpty else { return }
        confirmApply { _ in }
    }
    override func saveDraftForExit(completion: @escaping (Bool) -> Void) {
        commitWeight()
        guard message.stringValue.isEmpty else { completion(false); return }
        let changed = ranges.keys.sorted().filter { seat in
            needsPresetSave(for: seat) && !sameRange(ranges[seat] ?? [:], originalRanges[seat] ?? [:])
        }
        func saveNext(_ index: Int) {
            guard index < changed.count else {
                confirmApply(completion: completion)
                return
            }
            presentPresetSave(for: changed[index]) { saved in
                if saved { saveNext(index + 1) } else { completion(false) }
            }
        }
        saveNext(0)
    }
}
