import AppKit

final class SolveLibraryView: RangeOverlay {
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
            add(study.name, detail: seats) { try self.onStudy(study) }
        }
        if phase.selectedSegment == 1 {
            let referenced = Set(studies.flatMap { $0.streets.map { $0.solveID } })
            let parents = Set(entries.compactMap { $0.manifest.parentID })
            for entry in entries where !referenced.contains(entry.id) && !parents.contains(entry.id) {
                let seats = Set(entry.manifest.input.actionHistory.filter { $0.street == "Preflop" }.map { $0.seat })
                let count = max(2, seats.count)
                guard count == players else { continue }
                let input = entry.manifest.input
                add(input.board.map(cardDisplay).joined(separator: " "), detail: "\(input.oopSeat) vs \(input.ipSeat)") { try self.onOpen(entry) }
            }
        }
        if commands.isEmpty { rows.addArrangedSubview(NSTextField(labelWithString: "No saved solves")) }
    }
    @objc private func loadItem(_ sender: NSButton) {
        guard commands.indices.contains(sender.tag) else { return }
        do { try commands[sender.tag](); dismiss() }
        catch { message.stringValue = String(describing: error); message.textColor = .systemOrange }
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
    final class Category {
        let title: String
        let rake: String?
        let players: Int?
        let position: String?
        var children: [Category] = []
        init(_ title: String, rake: String? = nil, players: Int? = nil, position: String? = nil) {
            self.title=title; self.rake=rake; self.players=players; self.position=position
        }
    }
    struct Entry {
        let id: String
        let name: String
        let scope: PreflopRangeScope
        let profile: PreflopRangeProfile?
        let key: String?
        let scenario: String?
        var createdAt: Date? { profile?.createdAt }
    }
    let categories = NSOutlineView(), ranges = NSTableView()
    private(set) var roots: [Category] = []
    private(set) var entries: [Entry] = []
    private(set) var visibleEntries: [Entry] = []
    private let makePreflop: (Int, String) throws -> Preflop
    private let apply: ([String:[Double]], String, PreflopRangeProfile?, String?) throws -> Void
    private let load = NSButton(title: "Load", target: nil, action: nil)
    private var selectedEntry: Entry?
    private var mixes = [String:[Double]]()
    private static let dateFormat: DateFormatter = { let value=DateFormatter(); value.dateStyle = .short; value.timeStyle = .none; return value }()
    init(players: Int, stakes: String = "NL50", profiles: [PreflopRangeProfile], makePreflop: @escaping (Int, String) throws -> Preflop,
         apply: @escaping ([String:[Double]], String, PreflopRangeProfile?, String?) throws -> Void) {
        self.makePreflop=makePreflop; self.apply=apply
        super.init(title: "Load range", width: 964)
        roots = [Category("All ranges")]
        for rake in ["NL50", "NL500", "Unraked"] {
            let root=Category(rake, rake: rake)
            for count in stride(from: 9, through: 2, by: -1) {
                let table=Category(count == 2 ? "Heads-up" : "\(count)-max", rake: rake, players: count)
                table.children=Preflop.seats(for: count).map { Category($0,rake: rake,players: count,position: $0) }
                root.children.append(table)
                if rake == "NL500" && count != 6 { continue }
                for position in Preflop.seats(for: count) {
                    let scope=PreflopRangeScope(players: count,position: position,stakes: rake)
                    let seatIndex=Preflop.seats(for: count).firstIndex(of: position)!
                    var scenarios=[String]()
                    if rake == "Unraked" { scenarios=["Manual"] }
                    else {
                        if seatIndex < count-1 { scenarios.append("Opening decision") }
                        if seatIndex > 0 { scenarios.append("Facing a raise") }
                        if seatIndex < count-1 { scenarios.append("Facing a reraise") }
                    }
                    for scenario in scenarios {
                        entries.append(Entry(id: "\(rake)/\(count)/\(position)/\(scenario)", name: rake == "Unraked" ? "Blank range" : "GTO · \(scenario)", scope: scope, profile: nil, key: nil, scenario: scenario))
                    }
                }
            }
            roots.append(root)
        }
        for profile in profiles {
            for key in profile.decisions.keys.sorted() {
                entries.append(Entry(id: profile.id.uuidString+"/"+key, name: profile.name + (key.isEmpty ? "" : " · "+key.replacingOccurrences(of: "_",with: " ")), scope: profile.scope, profile: profile, key: key, scenario: nil))
            }
        }
        let categoryColumn=NSTableColumn(identifier: .init("category")); categoryColumn.width=430
        categories.addTableColumn(categoryColumn); categories.outlineTableColumn=categoryColumn
        categories.headerView=nil; categories.rowHeight=27; categories.indentationPerLevel=16
        categories.style = .sourceList; categories.backgroundColor = .clear
        categories.dataSource=self; categories.delegate=self
        categories.setAccessibilityLabel("Range categories")
        for (key,title,width) in [("name","Name",155.0),("rake","Rake",64.0),("players","Table",64.0),("position","Position",70.0),("created","Created",92.0)] {
            let column=NSTableColumn(identifier: .init(key)); column.title=title; column.width=width; column.minWidth=48
            column.sortDescriptorPrototype=NSSortDescriptor(key: key,ascending: key != "created")
            ranges.addTableColumn(column)
        }
        ranges.rowHeight=29; ranges.usesAlternatingRowBackgroundColors=true
        ranges.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        ranges.dataSource=self; ranges.delegate=self; ranges.target=self; ranges.doubleAction = #selector(commit)
        ranges.setAccessibilityLabel("Ranges")
        ranges.sortDescriptors=[NSSortDescriptor(key: "name",ascending: true)]
        func scroll(_ view: NSView) -> NSScrollView {
            let scroll=NSScrollView(); scroll.hasVerticalScroller=true; scroll.hasHorizontalScroller=true; scroll.autohidesScrollers=true
            scroll.drawsBackground=false; scroll.borderType = .lineBorder; scroll.documentView=view
            scroll.widthAnchor.constraint(equalToConstant: 450).isActive=true
            scroll.heightAnchor.constraint(equalToConstant: 390).isActive=true
            return scroll
        }
        let panes=NSStackView(views: [scroll(categories),scroll(ranges)]); panes.spacing=16; panes.alignment = .top
        panel.addArrangedSubview(panes)
        load.target=self; load.action = #selector(commit); _ = buttons(apply: load)
        categories.reloadData()
        if let root=roots.first(where: { $0.rake == stakes }) {
            categories.expandItem(root)
            if let table=root.children.first(where: { $0.players == players }) {
                categories.expandItem(table); categories.selectRowIndexes(IndexSet(integer: categories.row(forItem: table)),byExtendingSelection: false)
            }
        }
        reloadEntries()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? Category)?.children.count ?? roots.count }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? Category)?.children[index] ?? roots[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !(item as! Category).children.isEmpty }
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? { cell((item as! Category).title) }
    func outlineViewSelectionDidChange(_ notification: Notification) { reloadEntries() }
    private func cell(_ text: String) -> NSView {
        let label=NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 12)
        label.lineBreakMode = .byTruncatingTail; label.toolTip=text
        return label
    }
    func numberOfRows(in tableView: NSTableView) -> Int { visibleEntries.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard visibleEntries.indices.contains(row) else { return nil }
        let entry=visibleEntries[row], value: String
        switch tableColumn?.identifier.rawValue {
        case "rake": value=entry.scope.stakes
        case "players": value=entry.scope.players == 2 ? "HU" : "\(entry.scope.players)-max"
        case "position": value=entry.scope.position
        case "created": value=entry.createdAt.map { Self.dateFormat.string(from: $0) } ?? "—"
        default: value=entry.name
        }
        return cell(value)
    }
    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) { reloadEntries() }
    func tableViewSelectionDidChange(_ notification: Notification) { prepareSelection() }
    func reloadEntries() {
        let selectedID=selectedEntry?.id
        let filter=categories.item(atRow: categories.selectedRow) as? Category
        visibleEntries=entries.filter { entry in
            (filter?.rake == nil || filter?.rake == entry.scope.stakes) &&
            (filter?.players == nil || filter?.players == entry.scope.players) &&
            (filter?.position == nil || filter?.position == entry.scope.position)
        }
        visibleEntries.sort { a,b in
            for descriptor in ranges.sortDescriptors {
                let result: ComparisonResult
                switch descriptor.key {
                case "players": result=a.scope.players == b.scope.players ? .orderedSame : (a.scope.players < b.scope.players ? .orderedAscending : .orderedDescending)
                case "rake": result=a.scope.stakes.localizedStandardCompare(b.scope.stakes)
                case "position":
                    let aa=Preflop.seats(for: a.scope.players).firstIndex(of: a.scope.position) ?? 0
                    let bb=Preflop.seats(for: b.scope.players).firstIndex(of: b.scope.position) ?? 0
                    result=aa == bb ? a.scope.position.localizedStandardCompare(b.scope.position) : (aa < bb ? .orderedAscending : .orderedDescending)
                case "created": result=(a.createdAt ?? .distantPast).compare(b.createdAt ?? .distantPast)
                default: result=a.name.localizedStandardCompare(b.name)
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
        guard visibleEntries.indices.contains(ranges.selectedRow) else { return }
        let entry=visibleEntries[ranges.selectedRow]; selectedEntry=entry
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
    private struct Origin: Equatable { let profile: PreflopRangeProfile; let key: String; let category: Int }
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
    init(ranges: [String:[String:Double]], players: Int, stakes: String = "NL50", profiles: [PreflopRangeProfile], makePreflop: @escaping (Int, String) throws -> Preflop,
         onSave: @escaping (String,[String:Double],String,PreflopRangeProfile?,String?,Int) throws -> Void, onApply: @escaping ([String:[String:Double]]) throws -> Void) {
        self.ranges = ranges; self.originalRanges = ranges; self.players = players; self.stakes = stakes; self.profiles = profiles; self.makePreflop = makePreflop; self.onSave = onSave; self.onApply = onApply
        super.init(title: "Player ranges")
        player.addItems(withTitles: ranges.keys.sorted()); player.target = self; player.action = #selector(changePlayer)
        sourceAction.addItems(withTitles: ["Raise", "Call / Limp", "Continue"])
        savePresetButton.target=self; savePresetButton.action = #selector(savePreset)
        let tools = NSStackView(views: [player, sourceAction, savePresetButton, NSButton(title: "Load range", target: self, action: #selector(loadPreset))]); tools.spacing = 8; panel.addArrangedSubview(tools)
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
    private func refresh() {
        if let seat=player.titleOfSelectedItem {
            let current=ranges[seat] ?? [:]
            savePresetButton.isHidden = sameRange(current,originalRanges[seat] ?? [:]) ||
                (savedRanges[seat].map { sameRange(current,$0) } ?? false) ||
                (reusableRanges[seat] ?? []).contains { sameRange(current,$0) }
        }
        let values = ranges[player.titleOfSelectedItem ?? ""] ?? [:]
        let frequencies = Dictionary(uniqueKeysWithValues: hands.map { ($0, [values[$0] ?? 0, 1 - (values[$0] ?? 0)]) })
        grid.chart = Chart(source: "", spot: Spot(id: "", position: player.titleOfSelectedItem ?? "", actions: []), note: "", actions: ["Included", "Unassigned"], frequencies: frequencies)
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
        RangePresetPicker(players: players, stakes: stakes, profiles: profiles, makePreflop: makePreflop) { [weak self] mixes, name, profile, key in
            guard let self = self else { return }
            let before = self.editState()
            if let profile = profile, let key = key {
                self.origins[seat] = Origin(profile: profile,key: key,category: category)
            } else { self.origins[seat] = nil }
            self.ranges[seat] = mixes.mapValues { mix in category == 0 ? mix[3] : (category == 1 ? mix[1] + mix[2] : 1 - mix[0]) }
            self.reusableRanges[seat,default: []].append(self.ranges[seat]!)
            let after = self.editState()
            if before.ranges != after.ranges || before.origins != after.origins { self.editHistory.record(before: before, after: after) }
            self.refresh()
        }.present(in: content)
    }
    @objc private func savePreset() {
        commitWeight()
        guard message.stringValue.isEmpty, let seat = player.titleOfSelectedItem else { return }
        presentPresetSave(for: seat) { _ in }
    }
    private func presentPresetSave(for seat: String, completion: @escaping (Bool) -> Void) {
        guard let content = superview, let range = ranges[seat] else { completion(false); return }
        var origin = origins[seat]
        if let source = origin {
            let alert = NSAlert(); alert.messageText = "Edit saved range?"; alert.informativeText = source.profile.name
            alert.addButton(withTitle: "Edit range"); alert.addButton(withTitle: "New range"); alert.addButton(withTitle: "Cancel")
            let choice = alert.runModal()
            if choice == .alertThirdButtonReturn { completion(false); return }
            if choice == .alertSecondButtonReturn { origin = nil }
        }
        let editor = RangeNameEditor(value: origin?.profile.name ?? "", title: "Save \(seat) range") { [weak self] name in
            guard let self = self else { throw Failure("Range editor closed") }
            try self.onSave(seat, range, name, origin?.profile, origin?.key, origin?.category ?? 0)
            self.savedRanges[seat] = range; self.refresh()
        }
        editor.onFinish = completion
        editor.present(in: content)
    }
    @objc private func commit() {
        commitWeight()
        guard message.stringValue.isEmpty else { return }
        do { try onApply(ranges); dismissWithoutPrompt() }
        catch { message.stringValue = String(describing: error) }
    }
    override func saveDraftForExit(completion: @escaping (Bool) -> Void) {
        commitWeight()
        guard message.stringValue.isEmpty else { completion(false); return }
        let changed = ranges.keys.sorted().filter {
            let seat=$0, current=ranges[seat] ?? [:]
            return !sameRange(current, originalRanges[seat] ?? [:]) && !(savedRanges[seat].map { sameRange(current,$0) } ?? false) &&
                !(reusableRanges[seat] ?? []).contains { sameRange(current,$0) }
        }
        func saveNext(_ index: Int) {
            guard index < changed.count else {
                do { try onApply(ranges); dismissWithoutPrompt(); completion(true) }
                catch { message.stringValue = String(describing: error); completion(false) }
                return
            }
            presentPresetSave(for: changed[index]) { saved in
                if saved { saveNext(index + 1) } else { completion(false) }
            }
        }
        saveNext(0)
    }
}
