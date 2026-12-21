import AppKit

enum SuiCommandID: String, CaseIterable {
    case editUndo = "edit.undo", editRedo = "edit.redo"
    case solveSave = "solve.save", solveLoad = "solve.load"
    case rangeUse = "range.use", rangeEdit = "range.edit", rangeSave = "range.save", rangeLoad = "range.load", rangeDiscard = "range.discard"
    case gameOptions = "game.options"
    case historyPreflop = "history.preflop", historyFlop = "history.flop", historyTurn = "history.turn", historyRiver = "history.river"
    case chooseBoard = "board.choose", chooseFlop = "board.flop", chooseNextCard = "board.next"
    case solverStart = "solver.start", solverStop = "solver.stop", solverCancel = "solver.cancel"
    case lowMemory = "solver.lowmemory"
    case prepareLocks = "solver.preparelocks"
    case lockHand = "solver.lock", unlockHand = "solver.unlock"
    case toggleSuits = "view.suits"
}

struct SuiCommandDefinition {
    let id: SuiCommandID
    let title: String
    let menu: String
}

// App-owned actions share identifiers, names and dispatch across their surfaces.
// Standard text editing stays on AppKit's responder chain. Shortcut assignments
// follow the active range editor; see docs/interactions.md D01.
final class SuiCommands: NSObject, NSMenuItemValidation {
    static let definitions: [SuiCommandDefinition] = [
        .init(id: .editUndo, title: "Undo", menu: "Edit"),
        .init(id: .editRedo, title: "Redo", menu: "Edit"),
        .init(id: .solveSave, title: "Save solve", menu: "File"),
        .init(id: .solveLoad, title: "Load solve", menu: "File"),
        .init(id: .gameOptions, title: "Game", menu: "File"),
        .init(id: .rangeEdit, title: "Edit range", menu: "Range"),
        .init(id: .rangeUse, title: "Use range", menu: "Range"),
        .init(id: .rangeSave, title: "Save range", menu: "Range"),
        .init(id: .rangeLoad, title: "Load range", menu: "Range"),
        .init(id: .rangeDiscard, title: "Discard changes", menu: "Range"),
        .init(id: .historyPreflop, title: "Preflop", menu: "Navigate"),
        .init(id: .historyFlop, title: "Flop", menu: "Navigate"),
        .init(id: .historyTurn, title: "Turn", menu: "Navigate"),
        .init(id: .historyRiver, title: "River", menu: "Navigate"),
        .init(id: .chooseBoard, title: "Choose board…", menu: "Solve"),
        .init(id: .chooseFlop, title: "Choose flop…", menu: "Solve"),
        .init(id: .chooseNextCard, title: "Choose next card…", menu: "Solve"),
        .init(id: .lowMemory, title: "Low memory", menu: "Solve"),
        .init(id: .prepareLocks, title: "Set node locks…", menu: "Solve"),
        .init(id: .lockHand, title: "Lock selected hand…", menu: "Solve"),
        .init(id: .unlockHand, title: "Unlock selected hand", menu: "Solve"),
        .init(id: .solverStart, title: "Solve spot", menu: "Solve"),
        .init(id: .solverStop, title: "Stop now", menu: "Solve"),
        .init(id: .solverCancel, title: "Cancel solve", menu: "Solve"),
        .init(id: .toggleSuits, title: "Suit combinations", menu: "View")
    ]
    private let enabled: (SuiCommandID) -> Bool
    private let perform: (SuiCommandID) -> Void
    private let editingRange: () -> Bool
    private let modalActive: () -> Bool
    private var menuItems = [SuiCommandID:NSMenuItem]()
    private var checkStates = [SuiCommandID: () -> Bool]()
    init(editingRange: @escaping () -> Bool = { false }, modalActive: @escaping () -> Bool = { false }, enabled: @escaping (SuiCommandID) -> Bool, perform: @escaping (SuiCommandID) -> Void) {
        self.editingRange = editingRange; self.modalActive = modalActive; self.enabled = enabled; self.perform = perform
    }
    static func definition(_ id: SuiCommandID) -> SuiCommandDefinition { definitions.first { $0.id == id }! }
    func bind(_ button: NSButton, to id: SuiCommandID, title: String? = nil) {
        button.identifier = NSUserInterfaceItemIdentifier(id.rawValue)
        button.title = title ?? Self.definition(id).title
        button.target = self; button.action = #selector(invoke(_:))
        button.isEnabled = enabled(id)
    }
    func bindToggle(_ button: NSButton, to id: SuiCommandID, checked: @escaping () -> Bool) {
        bind(button, to: id)
        checkStates[id] = checked
        button.state = checked() ? .on : .off
    }
    private func menuItem(_ definition: SuiCommandDefinition) -> NSMenuItem {
        let item = NSMenuItem(title: definition.title, action: #selector(invoke(_:)), keyEquivalent: "")
        item.representedObject = definition.id.rawValue
        item.target = self
        return item
    }
    func popup(_ ids: [SuiCommandID], from button: NSButton) {
        let menu = NSMenu()
        for id in ids { menu.addItem(menuItem(Self.definition(id))) }
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: button.bounds.minY), in: button)
    }
    func menus() -> [NSMenuItem] {
        menuItems = [:]
        let roots = ["File", "Range", "Navigate", "Solve", "View"].map { name in
            let root = NSMenuItem(); root.title = name
            let menu = NSMenu(title: name); root.submenu = menu
            for definition in Self.definitions where definition.menu == name {
                let item = menuItem(definition)
                menu.addItem(item); menuItems[definition.id] = item
            }
            return root
        }
        refreshShortcuts()
        return roots
    }
    func editMenuItems() -> [NSMenuItem] {
        let items = Self.definitions.filter { $0.menu == "Edit" }.map { definition -> NSMenuItem in
            let item = NSMenuItem(title: definition.title, action: #selector(invoke(_:)), keyEquivalent: "")
            item.representedObject = definition.id.rawValue; item.target = self
            menuItems[definition.id] = item; return item
        }
        refreshShortcuts(); return items
    }
    func refreshShortcuts() {
        let save: SuiCommandID = editingRange() ? .rangeSave : .solveSave
        let load: SuiCommandID = editingRange() ? .rangeLoad : .solveLoad
        for (id,item) in menuItems {
            if id == .editUndo || id == .editRedo {
                item.keyEquivalent = "z"
                item.keyEquivalentModifierMask = id == .editRedo ? [.command,.shift] : .command
            } else {
                item.keyEquivalent = modalActive() ? "" : (id == save ? "s" : (id == load ? "o" : ""))
                item.keyEquivalentModifierMask = .command
            }
        }
    }
    @discardableResult func execute(_ id: SuiCommandID) -> Bool {
        guard enabled(id) else { return false }
        perform(id); return true
    }
    static func refreshButtons(in view: NSView) {
        if let button = view as? NSButton, let router = button.target as? SuiCommands,
           let value = button.identifier?.rawValue, let id = SuiCommandID(rawValue: value) {
            router.refreshShortcuts()
            button.isEnabled = router.enabled(id)
        }
        for child in view.subviews { refreshButtons(in: child) }
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        refreshShortcuts()
        guard let value = menuItem.representedObject as? String, let id = SuiCommandID(rawValue: value) else { return false }
        if let checked = checkStates[id] { menuItem.state = checked() ? .on : .off }
        return enabled(id)
    }
    @objc private func invoke(_ sender: Any?) {
        let value: String?
        if let item = sender as? NSMenuItem { value = item.representedObject as? String }
        else { value = (sender as? NSView)?.identifier?.rawValue }
        guard let value = value, let id = SuiCommandID(rawValue: value) else { return }
        execute(id)
        // AppKit toggles a checkbox before dispatch, even for a stale action.
        if let button = sender as? NSButton, let checked = checkStates[id] {
            button.state = checked() ? .on : .off
        }
    }
}
