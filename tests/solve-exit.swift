import AppKit

@main struct SolveExitChecks {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("sui-exit-" + UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let solver = URL(fileURLWithPath: CommandLine.arguments[1])
        let library = HandStudyStore(directory: temp.appendingPathComponent("hands"))
        let desktop = Desktop(root: solver.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake"),
                              spots: [], initial: nil, remainder: "fold", raiseBB: nil,
                              solveCache: SolveCache(directory: temp.appendingPathComponent("cache")), studyStore: library)
        desktop.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 900),
                                  styleMask: [.titled], backing: .buffered, defer: false)
        desktop.mode.addItems(withTitles: ["Preflop","Postflop"])
        desktop.mode.selectItem(at: 1)
        for n in 2...9 { desktop.tableSize.addItem(withTitle: "\(n)"); desktop.tableSize.lastItem?.tag = n }
        desktop.tableSize.selectItem(withTag: 6)
        desktop.stakesPicker.addItems(withTitles: ["NL50","NL500","Unraked"])
        desktop.configureHistory()
        let panel = desktop.historyPanel
        desktop.window.contentView!.addSubview(panel)
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.widthAnchor.constraint(equalToConstant: 1040).isActive = true
        desktop.showHistory([])
        let emptyHeight = panel.fittingSize.height
        assert(!panel.isHidden && !desktop.historyScroll.isHidden && emptyHeight > ActionHistoryStrip.height)
        desktop.configureSolverSettings()
        desktop.raiseLimitPicker.selectItem(at: 0)
        for button in desktop.betSizeButtons {
            button.state = PostflopBetSize.allCases[button.tag] == .third ? .on : .off
        }
        desktop.ip.stringValue = "AA"
        desktop.oop.stringValue = "KK"
        desktop.selectedBoard = ["2d","3h","4s","5h","6h"]
        let board = desktop.flopPicker(handoff: nil)
        board.diceButton.performClick(nil)
        assert(board.selected.count == 3 && board.selected != Array(desktop.selectedBoard.prefix(3)))
        let ranges = PostflopHandoff(oopSeat: "BB", ipSeat: "BTN", pot: 6, stack: 4,
                                    oopRange: ["KhKs":1], ipRange: ["AhAs":1], history: [], rangeSources: [:])
        let picker = desktop.flopPicker(handoff: ranges)
        picker.diceButton.performClick(nil)
        for _ in 0..<12 {
            let old = Set(picker.selected)
            assert(old.count == 3 && old.isDisjoint(with: ["As","Ah","Kh","Ks"]))
            picker.diceButton.performClick(nil)
            assert(Set(picker.selected) != old)
        }
        assert(desktop.selectedBoard.count == 5)
        let limited = CardPicker(title: "Flop", selected: [], used: ["As"], allowed: ["As","Ks","Qs","Js"], minimum: 3, maximum: 3)
        limited.diceButton.performClick(nil)
        assert(Set(limited.selected) == ["Ks","Qs","Js"])
        for used in [["As","Qd","2c"], ["As","Qd","2c","7h"]] {
            let street = used.count == 3 ? "Turn" : "River"
            let next = CardPicker(title: street, selected: [], used: used, allowed: ["As","Js","Ks"], minimum: 1, maximum: 1)
            assert(next.diceButton.image != nil && next.diceButton.title.isEmpty)
            for _ in 0..<4 {
                let old = next.selected
                next.diceButton.performClick(nil)
                assert(next.selected != old && [["Js"],["Ks"]].contains(next.selected))
            }
        }
        let none = CardPicker(title: "River", selected: [], used: ["As"], allowed: ["As"], minimum: 1, maximum: 1)
        assert(!none.diceButton.isEnabled)
        assert(desktop.commandEnabled(.chooseBoard) && desktop.windowShouldClose(desktop.window))
        func wait(_ done: () -> Bool) {
            let deadline = Date().addingTimeInterval(30)
            while !done() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.03)) }
            assert(done(), desktop.source.stringValue)
        }
        func editor() -> RangeNameEditor {
            desktop.window.contentView!.subviews.compactMap { $0 as? RangeNameEditor }.last!
        }
        // Use one small short-stack flop to exercise the real solver and the
        // deferred close request while a run is still in progress.
        desktop.selectedBoard = ["Qs","8d","7h"]
        desktop.pot.stringValue = "6"; desktop.stack.stringValue = "4"
        desktop.ip.stringValue = "T9s"; desktop.oop.stringValue = "JTs,43s"
        desktop.startSolve()
        assert(desktop.busy && !desktop.commandEnabled(.historyPreflop))
        desktop.chooseSolveExit = { _ in .save }
        var allowed: Bool?
        desktop.resolveHandExit { allowed = $0 }
        wait { !desktop.busy }
        assert(allowed == nil && desktop.needsSolveSave, desktop.source.stringValue)
        editor().dismiss()
        assert(allowed == false)
        let post = desktop.postflop!
        desktop.chooseSolveExit = { _ in .cancel }
        assert(!desktop.windowShouldClose(desktop.window))
        desktop.chooseSolveExit = { _ in fatalError("Setup changes must retain the solve") }
        let original = desktop.activeStudy!.id
        func navigation() -> [NSButton] {
            desktop.streetNavigation.arrangedSubviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }
        }
        assert(navigation().map(\.title) == ["Preflop","Flop"])
        for _ in 0..<3 {
            assert(navigation()[0].isEnabled, "Preflop disabled")
            assert(abs(panel.fittingSize.height - emptyHeight) < 0.1)
            navigation()[0].performClick(nil)
            assert(desktop.preflop?.actionHistory.isEmpty == true && desktop.postflop == nil, desktop.source.stringValue)
            assert(desktop.needsSolveSave && desktop.activeStudy?.id == original)
            assert(navigation().map(\.title) == ["Preflop","Flop"])
        }
        desktop.tableSize.selectItem(withTag: 9); desktop.changeTableSize()
        desktop.rakePicker.selectedSegment = 2; desktop.changeRake()
        assert(desktop.preflop?.players == 9 && desktop.preflop?.stakes == "Unraked")
        desktop.mode.selectItem(at: 1); desktop.changeMode()
        assert(desktop.commandEnabled(.chooseBoard) && desktop.commandEnabled(.historyFlop))
        var replacementPrompts = 0
        desktop.chooseSolveExit = { _ in replacementPrompts += 1; return .cancel }
        try desktop.beginSolve(post.input)
        assert(replacementPrompts == 1 && !desktop.busy && desktop.activeStudy?.id == original)
        navigation()[1].performClick(nil)
        assert(desktop.tableSize.selectedItem?.tag == 6 && desktop.rakePicker.selectedSegment == 0)
        assert(desktop.postflop?.board == post.board && desktop.activeStudy?.id == original)
        let restored = desktop.postflop!
        var prompts = 0
        desktop.chooseSolveExit = { _ in prompts += 1; return .cancel }
        desktop.showSavedSolves()
        let browser = desktop.window.contentView!.subviews.compactMap { $0 as? SolveLibraryView }.last!
        func findLoad(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.title == "Load" { return button }
            for child in view.subviews {
                if let button = findLoad(child) { return button }
            }
            return nil
        }
        assert(prompts == 0)
        findLoad(browser)!.performClick(nil)
        assert(prompts == 1 && browser.superview != nil && desktop.postflop === restored)
        browser.dismiss()
        desktop.chooseSolveExit = { _ in .save }
        assert(!desktop.windowShouldClose(desktop.window))
        editor().name.stringValue = "  "
        editor().saveShortcut?()
        assert(!editor().message.stringValue.isEmpty && desktop.postflop === restored)
        editor().dismiss()
        assert(desktop.needsSolveSave && desktop.postflop === restored)
        // Make only this disposable test store unwritable, then retry.
        let backup = temp.appendingPathComponent("paused")
        try fm.moveItem(at: library.directory, to: backup)
        try Data().write(to: library.directory)
        assert(!desktop.windowShouldClose(desktop.window))
        editor().name.stringValue = "Write failure"
        editor().saveShortcut?()
        assert(!editor().message.stringValue.isEmpty && desktop.postflop === restored)
        editor().dismiss()
        assert(desktop.needsSolveSave)
        try fm.removeItem(at: library.directory)
        try fm.moveItem(at: backup, to: library.directory)
        assert(desktop.commands.execute(.historyPreflop))
        desktop.resolveHandExit { allowed = $0 }
        editor().name.stringValue = "Random flop test"
        editor().saveShortcut?()
        assert(allowed == true && desktop.postflop == nil && desktop.mode.indexOfSelectedItem == 0)
        let study = try library.entries().first!
        assert(study.name == "Random flop test")
        try desktop.openStudy(study)
        assert(desktop.postflop?.board == post.board && !desktop.needsSolveSave)
        desktop.chooseSolveExit = { _ in fatalError("Unchanged saved solve prompted") }
        assert(desktop.windowShouldClose(desktop.window))
        try desktop.postflop!.advance("CHECK")
        try desktop.persistStudy()
        assert(desktop.needsSolveSave)
        desktop.saveStudy()
        editor().saveShortcut?()
        assert(!desktop.needsSolveSave)
        desktop.rewindAction(0)
        assert(desktop.needsSolveSave)
        desktop.showSavedSolves()
        let reload = desktop.window.contentView!.subviews.compactMap { $0 as? SolveLibraryView }.last!
        desktop.chooseSolveExit = { _ in .save }
        findLoad(reload)!.performClick(nil)
        editor().name.stringValue = "Saved on reload"
        editor().saveShortcut?()
        assert(reload.superview == nil && desktop.activeStudy?.name == "Saved on reload")
        assert(!desktop.needsSolveSave && desktop.postflop?.actionHistory.isEmpty == true)
        try desktop.postflop!.advance("CHECK")
        assert(desktop.needsSolveSave)
        desktop.chooseSolveExit = { _ in .discard }
        allowed = nil
        desktop.resolveHandExit { allowed = $0 }
        assert(allowed == true)
        assert(try! library.entries().contains { $0.id == study.id })
        desktop.window.close()
        print("Dice on all streets and solve exits passed. Tested a small real solve, stop and save, cancelled exits, failed writes, naming, rewind, reload and discard.")
    }
}
