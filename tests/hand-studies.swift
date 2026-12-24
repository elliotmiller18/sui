import Foundation
@testable import Sui

@main struct HandStudyChecks {
    static func main() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("sui-hand-study-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let solver = URL(fileURLWithPath: CommandLine.arguments[1])
        let library = solver.appendingPathComponent("preflop")
        let pre = try Preflop(root: library, players: 6, stakes: "NL50")
        try pre.advance("Raise to 2.5bb")
        let raise = try pre.currentChart()!.actions.first { $0.lowercased().hasPrefix("raise") }!
        try pre.advance(raise)
        let beforeCall = pre.actionHistory.count
        let beforePot = pre.pot
        let call = try pre.currentChart()!.actions.first { $0 == "Call" }!
        try pre.advance(call)
        assert(pre.finished)
        let beforeReraise = try pre.rewound(to: 1)
        assert(beforeReraise.actor == "HJ" && beforeReraise.pot == 4 && beforeReraise.history.count == 2)
        let callAgain = try pre.rewound(to: beforeCall)
        assert(callAgain.pot == beforePot && callAgain.actor == "UTG")
        try callAgain.advance(call)
        assert(callAgain.actionHistory == pre.actionHistory)
        assert(try! callAgain.handoff().ipRange == pre.handoff().ipRange)
        let source = try Preflop(root: library, players: 8, stakes: "NL50")
        let mixes = PreflopRangeProfile.mixes(from: try source.currentChart()!, legal: source.editableActions)
        let destination = try Preflop(root: library, players: 9, stakes: "NL50")
        try destination.importMixes(mixes, name: "8-max UTG")
        let firstProfile = destination.activeProfile!
        assert(destination.activeProfile!.scope.players == 9)
        assert(try! destination.editableMix(for: "AA") == mixes["AA"]!)
        try destination.advance("Raise to 2.5bb")
        try destination.importMixes(mixes, name: "Other player")
        assert(destination.rangeProfiles.count == 2)
        assert(destination.rangeProfiles["UTG"]!.decisions == firstProfile.decisions)
        assert(source.rangeProfiles.isEmpty)

        let presets = try PreflopRangeStore(directory: temp.appendingPathComponent("presets"))
        var sourceProfile = PreflopRangeProfile(scope: PreflopRangeScope(players: 8, position: "UTG", stakes: "NL50"))
        sourceProfile.decisions[""] = mixes
        sourceProfile = try presets.save(sourceProfile, name: "Original")
        let editing = try Preflop(root: library, players: 9, stakes: "NL50")
        try editing.beginRangeEdit()
        try editing.importMixes(mixes, name: sourceProfile.name, source: sourceProfile, sourceKey: "")
        try editing.setMix([0.1,0,0,0.9], for: ["AA"])
        let updated = try presets.saveEdited(editing.activeProfile!, decisionKey: editing.decisionKey, name: "Original") { _ in library }
        assert(updated.scope.players == 9 && updated.sourceProfileID == sourceProfile.id)
        assert(presets.ranges.count == 1 && presets.ranges[0].id == sourceProfile.id)
        assert(presets.ranges[0].scope.players == 8 && presets.ranges[0].decisions[""]!["AA"]! == [0.1,0,0,0.9])
        try editing.finishRangeEdit(updated)
        try editing.beginRangeEdit(clone: true)
        assert(editing.activeProfile!.sourceProfileID == nil && editing.activeProfile!.id != sourceProfile.id)
        try editing.setMix([0.2,0,0,0.8], for: ["AA"])
        _ = try presets.saveEdited(editing.activeProfile!, decisionKey: editing.decisionKey, name: "Copy") { _ in library }
        assert(presets.ranges.count == 2 && presets.ranges[0].decisions[""]!["AA"]! == [0.1,0,0,0.9])
        editing.discardRangeEdit()
        assert(editing.activeProfile!.sourceProfileID == sourceProfile.id)

        for count in 2...9 {
            let manual = try Preflop(root: temp.appendingPathComponent("no-chart-data"), players: count, stakes: "Unraked")
            let chart = try manual.currentChart()!
            assert(manual.activeProfile?.name == "Manual")
            assert(try! manual.defaultChart() == nil)
            assert(!chart.source.contains("GTO") && chart.frequencies["AA"]![chart.actions.firstIndex(of: "Fold")!] == 1)
            try manual.beginRangeEdit(); try manual.setMix([0,0,0,1], for: ["AA"])
            let kingRaise = Double(count) / 10
            try manual.setMix([1-kingRaise,0,0,kingRaise], for: ["KK"])
            let saved = try presets.save(manual.activeProfile!, name: "Unraked \(count)")
            try manual.finishRangeEdit(saved)
            assert(saved.scope.stakes == "Unraked")
            let opening = try manual.currentChart()!.actions.first { $0.hasPrefix("Raise") }!
            try manual.advance(opening)
            let rewound = try manual.rewound(to: 0)
            assert(rewound.stakes == "Unraked" && rewound.pot == 1.5 && (try! rewound.editableMix(for: "AA")) == [0,0,0,1])
        }
        let unraked = try Preflop(root: temp, players: 2, stakes: "Unraked")
        try unraked.setMix([0,0,0,1], for: ["AA"]); try unraked.advance("Raise to 3bb")
        try unraked.setMix([0,1,0,0], for: ["KK"]); try unraked.advance("Call")
        let manualHandoff = try unraked.handoff()
        assert(manualHandoff.oopRange["KK"] == 1 && manualHandoff.ipRange["AA"] == 1 && manualHandoff.pot == 6)
        let limped = try Preflop(root: temp, players: 2, stakes: "Unraked")
        try limped.setMix([0,0,1,0], for: ["AA"]); try limped.advance("Limp")
        let freeOption = try limped.currentChart()!
        assert(freeOption.actions.contains("Check") && freeOption.frequencies["KK"]![freeOption.actions.firstIndex(of: "Check")!] == 1)
        var manualStudy = HandStudy(name: "Unraked", players: 2, stakes: "Unraked", profiles: unraked.rangeProfiles, preflopActions: unraked.actionHistory, handoff: manualHandoff)
        manualStudy.history = unraked.actionHistory
        let manualStore = HandStudyStore(directory: temp.appendingPathComponent("unraked-studies"))
        try manualStore.save(manualStudy)
        assert(try! manualStore.entries()[0].stakes == "Unraked")
        assert(try! PreflopRangeStore(directory: temp.appendingPathComponent("presets")).ranges.contains { $0.scope.stakes == "Unraked" })

        // A deterministic bet / raise / call tree verifies exact node restoration
        // including chips and reach without relying on numerical convergence.
        func node(player: Int, actions: [String], combo: String, children: [String:Any] = [:]) -> [String:Any] {
            ["node_type":"action_node", "player":player, "actions":actions,
             "strategy":["actions":actions, "strategy":[combo:Array(repeating: 1.0 / Double(actions.count), count: actions.count)]], "childrens":children]
        }
        let chance: [String:Any] = ["node_type":"chance_node"]
        let tree = node(player: 1, actions: ["BET 2.000000"], combo: "AsAh", children: ["BET 2.000000":
            node(player: 0, actions: ["RAISE 6.000000","CALL"], combo: "KsKh", children: [
                "RAISE 6.000000": node(player: 1, actions: ["CALL"], combo: "AsAh", children: ["CALL":chance]), "CALL":chance])])
        let output = temp.appendingPathComponent("flop")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: tree).write(to: output.appendingPathComponent("result.json"))
        let input = PostflopInput(board: ["Qs","4h","2c"], pot: 6, stack: 20, ip: ["KhKs":1], oop: ["AhAs":1], seats: ["UTG","BB"])
        let post = try Postflop(input: input, output: output)
        try post.advance("BET 2.000000"); try post.advance("RAISE 6.000000"); try post.advance("CALL")
        assert(post.needsCard && post.pot == 18 && post.remaining == [14,14])
        let raised = try post.rewound(to: 1)
        assert(raised.pot == 8 && raised.actor == "UTG" && raised.remaining == [20,18])
        try raised.advance("RAISE 6.000000"); try raised.advance("CALL")
        assert(raised.actionHistory == post.actionHistory)
        let turn = try post.nextStreetInput("8s")
        assert(turn.pot == 18 && turn.stack == 14)
        let replay = try Postflop(input: input, output: output)
        try replay.replay(post.actionHistory)
        assert(replay.pot == post.pot && replay.remaining == post.remaining)
        do { _ = try post.rewound(to: -1); fatalError("Invalid rewind accepted") } catch {}
        let handoff = try pre.handoff()
        var study = HandStudy(name: "Full hand", players: 6, stakes: "NL50", profiles: destination.rangeProfiles, preflopActions: pre.actionHistory, handoff: handoff)
        let flop = StudyStreet(solveID: UUID(), input: input)
        let savedTurn = StudyStreet(parentID: flop.id, solveID: UUID(), input: turn)
        var river = turn
        river.actionHistory = post.actionHistory
        let savedRiver = StudyStreet(parentID: savedTurn.id, solveID: UUID(), input: river)
        let otherBranch = StudyStreet(parentID: flop.id, solveID: UUID(), input: turn)
        study.streets = [flop,savedTurn,savedRiver,otherBranch]
        study.currentStreetID = savedRiver.id; study.currentSolveID = savedRiver.solveID; study.history = post.actionHistory
        assert(try! study.activeLine().map { $0.id } == [flop.id,savedTurn.id,savedRiver.id])
        let store = HandStudyStore(directory: temp.appendingPathComponent("studies"))
        try store.save(study)
        study.name = "Renamed"; try store.save(study)
        let reopened = try HandStudyStore(directory: store.directory).entries()
        assert(reopened.count == 1 && reopened[0].name == "Renamed")
        assert(reopened[0].handoff!.oopRange == handoff.oopRange)
        assert(reopened[0].preflopActions == pre.actionHistory)
        assert(reopened[0].profiles["UTG"]!.decisions == firstProfile.decisions)
        assert(try! reopened[0].activeLine().map { $0.id } == [flop.id,savedTurn.id,savedRiver.id])
        study.lineTipID = savedRiver.id; study.currentStreetID = flop.id
        assert(try! study.activeLine().map { $0.id } == [flop.id,savedTurn.id,savedRiver.id])
        study.lineTipID = nil; study.currentStreetID = otherBranch.id
        assert(try! study.activeLine().map { $0.id } == [flop.id,otherBranch.id])
        print("Hand studies passed: preflop reraise rewinds, cross-table independent presets, postflop node replay, pot/stacks/reach, full-hand roundtrip and branch ancestry.")
    }
}
