import AppKit

@main struct NodeLockControllerChecks {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let home = URL(fileURLWithPath: CommandLine.arguments[1])
        let desktop = Desktop(root: home, spots: [], initial: nil, remainder: "fold", raiseBB: nil,
                              solveCache: SolveCache(directory: temp.appendingPathComponent("cache")),
                              studyStore: HandStudyStore(directory: temp.appendingPathComponent("hands")))
        desktop.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 800),
                                  styleMask: [.titled], backing: .buffered, defer: false)
        desktop.mode.addItems(withTitles: ["Preflop", "Postflop"])
        desktop.mode.selectItem(at: 1)
        var input = try PostflopInput(board: "Qs,8d,7h,2c,3s", pot: "4", stack: "2", ip: "KJo", oop: "AA")
        input.betSizes = [.allin]
        // Prepare the legal tree with no evaluator files and a sub-megabyte budget.
        let treeOnly = temp.appendingPathComponent("tree-only")
        try fm.createDirectory(at: treeOnly, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: treeOnly.appendingPathComponent("console_solver"), withDestinationURL: home.appendingPathComponent("console_solver"))
        try fm.createSymbolicLink(at: treeOnly.appendingPathComponent("libomp.dylib"), withDestinationURL: home.appendingPathComponent("libomp.dylib"))
        let flop = try PostflopInput(board: "Qs,8d,7h", pot: "4", stack: "2", ip: "KJo", oop: "AA")
        let tree = try describeStreet(flop, home: treeOnly)
        assert(tree.player == 1 && tree.children["CHECK"]?.player == 0)
        assert(tree.children["CHECK"]?.children["CHECK"] == nil)

        desktop.betSizeButtons = PostflopBetSize.allCases.enumerated().map { index, size in
            let button = NSButton(checkboxWithTitle: size.title, target: nil, action: nil)
            button.tag = index; button.state = size == .allin ? .on : .off
            return button
        }
        desktop.raiseLimitPicker.addItems(withTitles: ["0", "1", "2"])
        desktop.raiseLimitPicker.selectItem(at: 0)
        desktop.storageBudget.stringValue = "1"
        desktop.selectedBoard = input.board
        desktop.pot.stringValue = "4"
        desktop.stack.stringValue = "2"
        desktop.ip.stringValue = "KJo"
        desktop.oop.stringValue = "AA"
        assert(desktop.commands.execute(.lowMemory))
        assert(desktop.commands.execute(.prepareLocks))
        assert(!desktop.commands.execute(.lowMemory))
        let draft = desktop.window.contentView!.subviews.compactMap { $0 as? NodeLockSetupEditor }.last!
        assert(!desktop.commandEnabled(.solverStart) && !desktop.busy)
        func controls(_ view: NSView) -> [NSControl] {
            (view as? NSControl).map { [$0] } ?? view.subviews.flatMap(controls)
        }
        func button(_ title: String) -> NSButton {
            controls(draft).compactMap { $0 as? NSButton }.first { $0.title == title }!
        }
        func wait(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(30)
            while !condition() && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            assert(condition())
        }
        wait { button("Lock hand…").isEnabled && controls(draft).contains {
            ($0 as? NSPopUpButton)?.itemTitles.contains("Check") == true
        } }
        let branch = controls(draft).compactMap { $0 as? NSPopUpButton }.first!
        branch.selectItem(withTitle: "Check")
        NSApp.sendAction(branch.action!, to: branch.target, from: branch)
        button("Lock hand…").performClick(nil)
        let mix = desktop.window.contentView!.subviews.compactMap { $0 as? RangeMixEditor }.last!
        mix.saveDraftForExit { assert($0) }
        assert(!desktop.busy && desktop.postflop == nil)
        button("Solve with locks").performClick(nil)
        assert(desktop.commands.execute(.solverCancel))
        wait { !desktop.busy }
        assert(desktop.postflop == nil && desktop.commands.execute(.prepareLocks))
        let retry = desktop.window.contentView!.subviews.compactMap { $0 as? NodeLockSetupEditor }.last!
        let retrySolve = controls(retry).compactMap { $0 as? NSButton }.first { $0.title == "Solve with locks" }!
        wait { retrySolve.isEnabled }
        retrySolve.performClick(nil)
        wait { !desktop.busy }
        let first = desktop.postflop!
        assert(first.input.lowMemory == true)
        let compact = try desktop.solveCache.identity(input: first.input, home: home)
        var standard = first.input
        standard.lowMemory = false
        let normal = try desktop.solveCache.identity(input: standard, home: home)
        assert(compact.options == "safe,compact-river" && normal.options == "safe" && compact != normal)
        assert(first.input.nodeLocks?.first?.path == ["CHECK"])
        try first.advance("CHECK")
        assert(first.lock(for: "KJo") != nil)
        let initialEntries = try desktop.studyStore.entries()
        assert(initialEntries.count == 1)

        // Retain the original post-solve editing path in a fresh study.
        desktop.activeStudy = nil
        let post = try solvePostflop(input, home: home, output: temp.appendingPathComponent("source"))
        try post.advance("CHECK")
        desktop.postflop = post
        desktop.grid.selected = "KJo"
        desktop.renderPostflop()
        assert(desktop.commands.execute(.lockHand))
        let editor = desktop.window.contentView!.subviews.compactMap { $0 as? RangeMixEditor }.last!
        assert(!desktop.commandEnabled(.lockHand))
        editor.dismiss()
        assert(!desktop.busy && desktop.postflop === post)
        assert(desktop.commands.execute(.lockHand))
        let applied = desktop.window.contentView!.subviews.compactMap { $0 as? RangeMixEditor }.last!
        applied.saveDraftForExit { assert($0) }
        func waitForSolve() {
            let deadline = Date().addingTimeInterval(30)
            while desktop.busy && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            assert(!desktop.busy)
        }
        waitForSolve()
        assert(desktop.postflop?.decisionPath == ["CHECK"])
        assert(desktop.postflop?.lock(for: "KJo") != nil, desktop.source.stringValue)
        let saved = try desktop.studyStore.entries().first { $0.currentSolveID == desktop.activeStudy?.currentSolveID }!
        try desktop.openStudy(saved)
        assert(desktop.commandEnabled(.unlockHand))
        assert(desktop.commands.execute(.unlockHand))
        waitForSolve()
        assert(desktop.postflop?.decisionPath == ["CHECK"] && desktop.postflop?.input.isLocked == false)
        assert(!desktop.commandEnabled(.unlockHand))
        print("Node lock controller checks passed")
    }
}
