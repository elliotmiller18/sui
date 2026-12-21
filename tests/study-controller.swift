import AppKit

@main struct StudyControllerChecks {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("sui-study-controller-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let solver = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = solver.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake")
        let cache = SolveCache(directory: temp.appendingPathComponent("strategies"))
        let store = HandStudyStore(directory: temp.appendingPathComponent("hands"))
        let desktop = Desktop(root: root, spots: [], initial: nil, remainder: "fold", raiseBB: nil, solveCache: cache, studyStore: store)
        // Exercise controller/storage without showing a window or touching user data.
        desktop.window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1180,height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        desktop.mode.addItems(withTitles: ["Preflop","Postflop"])
        for count in 2...9 { desktop.tableSize.addItem(withTitle: "\(count)"); desktop.tableSize.lastItem?.tag = count }
        desktop.tableSize.selectItem(withTag: 6)
        desktop.stakesPicker.addItems(withTitles: ["NL50","NL500","Unraked"])
        desktop.configureHistory()
        desktop.raiseLimitPicker.addItems(withTitles: ["0","1","2"])
        let pre = try Preflop(root: solver.appendingPathComponent("preflop"), players: 6, stakes: "NL50")
        try pre.advance("Raise to 2.5bb")
        while pre.actor != "BB" { try pre.advance("Fold") }
        try pre.advance("Call"); assert(pre.finished)
        desktop.preflop = pre
        var input = PostflopInput(board: ["Qs","4h","2c"], pot: 6, stack: 20, ip: ["KhKs":1], oop: ["AhAs":1], seats: ["UTG","BB"])
        input.actionHistory = pre.actionHistory
        let handoff = PostflopHandoff(oopSeat: "BB", ipSeat: "UTG", pot: 6, stack: 20, oopRange: input.oop, ipRange: input.ip, history: pre.history, rangeSources: [:], actionHistory: pre.actionHistory)
        func tree(player: Int, actions: [String], combo: String, children: [String:Any] = [:]) -> [String:Any] {
            ["node_type":"action_node", "player":player, "actions":actions, "strategy":["actions":actions,"strategy":[combo:Array(repeating: 1.0 / Double(actions.count),count: actions.count)]], "childrens":children]
        }
        let fixture = tree(player: 1, actions: ["BET 2.000000"], combo: "AsAh", children: ["BET 2.000000":
            tree(player: 0, actions: ["RAISE 6.000000"], combo: "KsKh", children: ["RAISE 6.000000":
                tree(player: 1, actions: ["CALL"], combo: "AsAh", children: ["CALL":["node_type":"chance_node"]])])])
        var tip: UUID?
        for card in ["", "8s", "3d"] {
            if !card.isEmpty { input = try desktop.postflop!.nextStreetInput(card) }
            let output = temp.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: output, withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: fixture).write(to: output.appendingPathComponent("result.json"))
            let identity = try SolveCache.identity(input: input, engine: "fixture", options: "baseline")
            let saved = try cache.save(input: input, output: output, identity: identity)
            desktop.postflop = try Postflop(input: input, output: saved.directory)
            try desktop.recordStreet(input: input, output: saved.directory, handoff: handoff, parentID: tip)
            tip = desktop.activeStudy!.currentStreetID
            if input.board.count < 5 {
                try desktop.postflop!.advance("BET 2.000000")
                try desktop.postflop!.advance("RAISE 6.000000")
                try desktop.postflop!.advance("CALL")
                try desktop.persistStudy()
            }
        }
        let saved = try store.entries()
        assert(saved.count == 1 && saved[0].streets.count == 3)
        assert(try! saved[0].activeLine().map { $0.input.board.count } == [3,4,5])
        try desktop.openStudy(saved[0])
        assert(desktop.postflop!.board.count == 5 && desktop.preflop!.finished)
        assert(desktop.seatTile.seat == "BB" && !desktop.seatTile.isHidden)
        assert(desktop.potAmount.stringValue == "\(desktop.postflop!.pot.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))) BB")
        assert(desktop.streetSolves.entries.count == 3)
        // Starting another line is reversible, even after changing the table.
        desktop.chooseSolveExit = { _ in fatalError("Preflop navigation replaced the solve") }
        let height = desktop.historyPanel.fittingSize.height
        for _ in 0..<3 {
            assert(desktop.commands.execute(.historyPreflop))
            assert(desktop.preflop?.actor == "UTG" && desktop.preflop?.actionHistory.isEmpty == true)
            assert(desktop.historyPanel.fittingSize.height == height)
            assert(desktop.activeStudy?.id == saved[0].id && !desktop.needsSolveSave)
            assert(desktop.commandEnabled(.historyFlop) && desktop.commandEnabled(.historyRiver))
        }
        try desktop.preflop!.advance("Fold")
        desktop.renderPreflop()
        try desktop.persistStudy()
        let original = try store.entries()[0]
        assert(original.preflopActions == pre.actionHistory && original.currentStreetID == saved[0].currentStreetID)
        desktop.historyStrip.onStreet?("Preflop")
        assert(desktop.preflop?.actor == "UTG")
        desktop.tableSize.selectItem(withTag: 9); desktop.changeTableSize()
        assert(desktop.preflop?.players == 9)
        assert(desktop.commands.execute(.historyRiver))
        assert(desktop.postflop?.board.count == 5 && desktop.preflop?.actionHistory == pre.actionHistory)
        assert(desktop.tableSize.selectedItem?.tag == 6 && !desktop.needsSolveSave)
        desktop.rewindAction(pre.actionHistory.count + 1)
        assert(desktop.postflop!.board.count == 3 && desktop.postflop!.pot == 8 && desktop.postflop!.actor == "UTG")
        assert(desktop.seatTile.seat == "UTG" && desktop.potAmount.stringValue == "8 BB" && desktop.status.isHidden)
        try desktop.persistStudy()
        let rewound = try store.entries()[0]
        assert(try! rewound.activeLine().map { $0.input.board.count } == [3,4,5])
        try desktop.openStudy(rewound)
        assert(desktop.postflop!.board.count == 3 && desktop.postflop!.pot == 8)
        assert(desktop.streetSolves.entries[5] != nil)
        desktop.rewindAction(1)
        assert(desktop.preflop!.actor == "HJ" && desktop.preflop!.pot == 4 && desktop.postflop == nil)
        assert(desktop.seatTile.seat == "HJ" && desktop.potAmount.stringValue == "4 BB")
        // Rewinding into preflop restores the controls for that decision.
        desktop.rangeStore = try PreflopRangeStore(directory: temp.appendingPathComponent("ranges"))
        assert(desktop.commands.execute(.rangeEdit))
        assert(desktop.preflop!.isEditingRange && desktop.resetButton.title == "Use range")
        assert(desktop.saveRangeButton.isHidden && !desktop.rangeMenuCommands.contains(.rangeLoad))
        desktop.discardRangeChanges()
        assert(!desktop.preflop!.isEditingRange && desktop.resetButton.isHidden)
        assert(desktop.saveRangeButton.isHidden && desktop.rangeMenuCommands.contains(.rangeLoad))
        desktop.preflop = nil; desktop.postflop = nil; desktop.mode.selectItem(at: 1)
        desktop.refreshRangePicker()
        assert(desktop.resetButton.isHidden && desktop.saveRangeButton.isHidden && desktop.rangeMenuCommands.contains(.rangeLoad))
        let unraked = try Preflop(root: temp, players: 2, stakes: "Unraked")
        try unraked.setMix([0,0,0,1], for: "AA"); try unraked.advance("Raise to 3bb")
        try unraked.setMix([0,1,0,0], for: "KK"); try unraked.advance("Call")
        var manualStudy = HandStudy(name: "Unraked", players: 2, stakes: "Unraked", profiles: unraked.rangeProfiles, preflopActions: unraked.actionHistory, handoff: try unraked.handoff())
        manualStudy.history = unraked.actionHistory
        try desktop.openStudy(manualStudy)
        assert(desktop.stakesPicker.titleOfSelectedItem == "Unraked" && desktop.rakePicker.selectedSegment == 2)
        assert(desktop.pendingHandoff!.oopRange["KK"] == 1)
        assert(desktop.seatTile.seat == "BB" && desktop.opponentSeatTile.seat == "SB")
        desktop.rewindAction(0)
        assert(desktop.preflop!.stakes == "Unraked" && (try! desktop.preflop!.editableMix(for: "AA")) == [0,0,0,1])
        desktop.tableSize.selectItem(withTag: 9); desktop.changeMode()
        assert(desktop.preflop!.stakes == "Unraked" && desktop.preflop!.players == 9)
        desktop.window.close()
        print("Study controller passed: one hand across three strategy packages, reopen, per-node rewind, preserved later streets, preflop rewind and range controls after rewind.")
    }
}
