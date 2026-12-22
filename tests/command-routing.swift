import AppKit

@main struct CommandChecks {
    static func main() throws {
        _ = NSApplication.shared
        let definitions = SuiCommands.definitions
        assert(Set(definitions.map { $0.id }) == Set(SuiCommandID.allCases))
        assert(definitions.count == SuiCommandID.allCases.count)
        var allowed = Set<SuiCommandID>(), invoked = [SuiCommandID]()
        var editingContext = false, modalContext = false
        let router = SuiCommands(editingRange: { editingContext }, modalActive: { modalContext }, enabled: { allowed.contains($0) }, perform: { invoked.append($0) })
        let button = NSButton(); router.bind(button, to: .rangeSave)
        let menus = router.menus()
        let menuItems = menus.flatMap { $0.submenu!.items } + router.editMenuItems()
        assert(!menuItems.contains { ["New hand", "Random flop…"].contains($0.title) })
        let saveRange = menuItems.first { ($0.representedObject as? String) == "range.save" }!
        assert(!button.isEnabled && !router.validateMenuItem(saveRange))
        assert(!router.execute(.rangeSave) && invoked.isEmpty)
        allowed.insert(.rangeSave); SuiCommands.refreshButtons(in: button)
        assert(button.isEnabled && router.validateMenuItem(saveRange))
        button.performClick(nil)
        assert(invoked == [.rangeSave])
        allowed.remove(.rangeSave)
        NSApp.sendAction(saveRange.action!, to: saveRange.target, from: saveRange)
        assert(invoked == [.rangeSave], "Stale menu state executed a disabled command")
        func key(_ id: SuiCommandID) -> String { menuItems.first { ($0.representedObject as? String) == id.rawValue }!.keyEquivalent }
        assert(key(.solveSave) == "s" && key(.solveLoad) == "o" && key(.rangeSave).isEmpty && key(.rangeLoad).isEmpty)
        editingContext = true; router.refreshShortcuts()
        assert(key(.rangeSave) == "s" && key(.rangeLoad) == "o" && key(.solveSave).isEmpty && key(.solveLoad).isEmpty)
        assert(key(.editUndo) == "z" && key(.editRedo) == "z")
        let redoItem = menuItems.first { ($0.representedObject as? String) == "edit.redo" }!
        assert(redoItem.keyEquivalentModifierMask == [.command,.shift])
        assert(menuItems.filter { !$0.keyEquivalent.isEmpty }.count == 4)
        modalContext = true; router.refreshShortcuts()
        assert(menuItems.filter { ($0.representedObject as? String)?.hasPrefix("edit.") != true }.allSatisfy { $0.keyEquivalent.isEmpty }, "Background save/load keys stole modal input")
        modalContext = false; router.refreshShortcuts()
        assert(key(.rangeSave) == "s" && key(.rangeLoad) == "o")

        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("sui-command-check-" + UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let solver = URL(fileURLWithPath: CommandLine.arguments[1])
        let desktop = Desktop(root: solver.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake"), spots: [], initial: nil, remainder: "fold", raiseBB: nil,
                              solveCache: SolveCache(directory: temp.appendingPathComponent("strategies")), studyStore: HandStudyStore(directory: temp.appendingPathComponent("hands")))
        desktop.window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1180,height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        desktop.mode.addItems(withTitles: ["Preflop","Postflop"])
        desktop.configureSolverSettings()
        desktop.window.contentView!.addSubview(desktop.betSizePicker)
        assert(!desktop.commands.execute(.lowMemory))
        desktop.tableSize.addItem(withTitle: "6 players"); desktop.tableSize.lastItem?.tag = 6
        desktop.stakesPicker.addItems(withTitles: ["NL50","NL500","Unraked"])
        desktop.rangeStore = try PreflopRangeStore(directory: temp.appendingPathComponent("ranges"))
        desktop.preflop = try Preflop(root: solver.appendingPathComponent("preflop"), players: 6, stakes: "NL50")
        assert(desktop.commandEnabled(.solveLoad) && desktop.commandEnabled(.rangeEdit))
        desktop.refreshRangePicker()
        assert(desktop.saveStudyButton.isHidden && !desktop.commandEnabled(.solveSave))
        assert(desktop.commandEnabled(.gameOptions) && desktop.rangeMenuCommands == [.rangeLoad, .rangeEdit])
        assert(!desktop.rangeButton.isHidden)
        assert(!desktop.commandEnabled(.rangeSave) && desktop.commandEnabled(.rangeLoad))
        desktop.commands.execute(.rangeEdit)
        assert(desktop.preflop!.isEditingRange)
        assert(desktop.rangeButton.isHidden && desktop.rangeMenuCommands.isEmpty)
        assert(!desktop.resetButton.isHidden && !desktop.discardRangeButton.isHidden)
        assert(!desktop.commandEnabled(.rangeSave) && desktop.commandEnabled(.rangeLoad))
        assert(desktop.commandEnabled(.solveLoad) && desktop.commandEnabled(.historyPreflop))
        try desktop.preflop!.setMix([1,0,0,0], for: "AA")
        assert(desktop.commandEnabled(.rangeSave))
        desktop.chooseDraftExit = { _ in .cancel }
        assert(desktop.commands.execute(.historyPreflop) && desktop.preflop!.isEditingRange)
        desktop.commands.execute(.rangeDiscard)
        assert(!desktop.preflop!.isEditingRange && !desktop.rangeButton.isHidden)

        let load = NSButton(); desktop.commands.bind(load, to: .solveLoad)
        desktop.window.contentView!.addSubview(load)
        assert(load.isEnabled)
        let overlay = RangeOverlay(title: "Test")
        overlay.present(in: desktop.window.contentView!)
        assert(!load.isEnabled && !desktop.commandEnabled(.solveLoad))
        let nested = RangeOverlay(title: "Nested")
        nested.present(in: desktop.window.contentView!)
        nested.dismiss()
        assert(!load.isEnabled, "Closing a nested editor exposed background commands")
        overlay.dismiss()
        assert(load.isEnabled && desktop.commandEnabled(.solveLoad))

        desktop.busy = true; desktop.stopNowButton.isEnabled = true
        assert(desktop.commandEnabled(.solverStop) && desktop.commandEnabled(.solverCancel))
        assert(!desktop.commandEnabled(.solveSave) && !desktop.commandEnabled(.chooseBoard))
        desktop.stopNowButton.isEnabled = false
        assert(!desktop.commandEnabled(.solverStop))
        desktop.resettingSolve = true
        assert(!desktop.commandEnabled(.solverCancel))
        desktop.busy = false; desktop.resettingSolve = false
        desktop.mode.selectItem(at: 1); desktop.setup.isHidden = false
        assert(desktop.commandEnabled(.chooseBoard) && desktop.commandEnabled(.solverStart))
        desktop.refreshRangePicker()
        assert(!desktop.saveStudyButton.isHidden && desktop.commandEnabled(.solveSave))
        assert(!desktop.commandEnabled(.chooseFlop) && !desktop.commandEnabled(.historyRiver))
        let low = desktop.lowMemoryButton
        let row = desktop.betSizePicker.arrangedSubviews[1] as! NSStackView
        assert(row.arrangedSubviews[1] === desktop.storageBudget && row.arrangedSubviews[2] === low)
        let solveItems = desktop.commands.menus().flatMap { $0.submenu!.items }
        let item = solveItems.first { ($0.representedObject as? String) == "solver.lowmemory" }!
        SuiCommands.refreshButtons(in: desktop.betSizePicker)
        let budget = desktop.storageBudget.stringValue
        assert(low.isEnabled && low.state == .off && low.title == "Low memory")
        low.performClick(nil)
        assert(desktop.lowMemoryEnabled && desktop.commands.validateMenuItem(item) && item.state == .on)
        assert(desktop.storageBudget.stringValue == budget)
        desktop.busy = true
        NSApp.sendAction(item.action!, to: item.target, from: item)
        assert(low.state == .on && !desktop.commands.validateMenuItem(item))
        desktop.busy = false
        NSApp.sendAction(item.action!, to: item.target, from: item)
        assert(!desktop.lowMemoryEnabled && low.state == .off)
        var saved = try PostflopInput(board: "Qs,4h,2c", pot: "6", stack: "10", ip: "KK", oop: "AA")
        saved.lowMemory = true
        desktop.restoreSolveSettings(saved)
        assert(low.state == .on && desktop.commands.validateMenuItem(item) && item.state == .on)
        // Threads belong to this Mac. Restoring a solve leaves them alone.
        let threads = desktop.threadPicker
        assert(row.arrangedSubviews.contains(threads) && threads.numberOfItems == solverThreadLimit)
        assert(threads.titleOfSelectedItem == String(solverThreads))
        threads.selectItem(at: 0)
        NSApp.sendAction(threads.action!, to: threads.target, from: threads)
        assert(solverThreads == 1)
        desktop.restoreSolveSettings(saved)
        assert(threads.titleOfSelectedItem == "1" && solverThreads == 1)
        UserDefaults.standard.removeObject(forKey: solverThreadsKey)
        // Fits the narrowest window the app allows, 1100 points.
        let panel = desktop.betSizePicker.fittingSize.width
        assert(panel >= row.fittingSize.width + 32 && panel < 1000)
        desktop.betSizePicker.isHidden = true
        assert(!desktop.commands.execute(.lowMemory))
        desktop.window.close()
        print("Commands passed: complete catalog, button/menu routing, stale-state rejection, edit/solve availability and nested modal ownership.")
    }
}
