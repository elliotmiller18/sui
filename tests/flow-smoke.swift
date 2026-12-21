import Foundation

@main struct FlowSmoke {
    static func main() throws {
        let home = defaultSolver()!
        let root = home.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake")
        let pre = try Preflop(root: root)
        assert(pre.actor == "UTG")
        let opening = try pre.currentChart()!; assert(opening.actions.contains("Raise to 2.5bb"))
        try pre.advance("Raise to 2.5bb")
        assert(pre.actor == "HJ")
        let response = try pre.currentChart()!; assert(response.actions.contains("Raise to 8.5bb"))
        try pre.advance("Fold"); assert(pre.actor == "CO")
        try pre.advance("Fold"); assert(pre.actor == "BTN")
        let btn = try pre.currentChart()!; assert(btn.actions.contains("Call"))
        try pre.advance("Call"); assert(pre.finished && pre.folded.count == 4)
        let handoff = try pre.handoff()
        assert(handoff.oopSeat == "UTG" && handoff.ipSeat == "BTN")
        assert(handoff.pot == 6.5 && handoff.stack == 97.5)
        assert(handoff.actionHistory == pre.actionHistory && pre.actionHistory.count == pre.history.count / 2)
        assert(pre.actionHistory.first?.seat == "UTG" && pre.actionHistory.first?.amountBB == 2.5)
        assert(pre.actionHistory.contains { $0.seat == "BTN" && $0.kind == "Call" && $0.amountBB == 2.5 })
        let openingRange = try parseRange(String(contentsOf: root.appendingPathComponent("UTG/UTG_2.5bb.txt"), encoding: .utf8))
        assert(handoff.oopRange == openingRange)
        let carried = try handoff.input(flop: "Qs,8d,7h")
        assert(carried.oop == handoff.oopRange && carried.ip == handoff.ipRange)
        assert(carried.ipSeat == "BTN" && carried.oopSeat == "UTG")
        assert(carried.actionHistory == handoff.actionHistory)
        do { _ = try handoff.input(flop: "Qs,8d,7h,2c"); fatalError("Turn accepted as flop") } catch {}
        let blind = try Preflop(root: root)
        try blind.advance("Raise to 2.5bb")
        for _ in 0..<4 { try blind.advance("Fold") }
        try blind.advance("Call")
        let blindHandoff = try blind.handoff()
        assert(blindHandoff.oopSeat == "BB" && blindHandoff.ipSeat == "UTG")
        assert(blindHandoff.pot == 5.5 && blindHandoff.stack == 97.5)
        let folds = try Preflop(root: root)
        for _ in 0..<5 { _ = try folds.currentChart(); try folds.advance("Fold") }
        assert(folds.finished && folds.message.contains("BB wins"))
        let raised = try Preflop(root: root)
        try raised.advance("Raise to 2.5bb"); try raised.advance("Raise to 8.5bb")
        assert(raised.actor == "UTG"); _ = try raised.currentChart()
        try raised.advance("Call")
        let reraised = try raised.handoff()
        assert(reraised.pot == 18.5 && reraised.stack == 91.5)
        assert(reraised.oopRange != openingRange)
        let expectedReraiseRange = try parseRange(String(contentsOfFile: reraised.rangeSources["UTG"]!, encoding: .utf8))
        assert(reraised.oopRange == expectedReraiseRange)
        // Written for Sui by us: cumulative file reach must be conditional in the response grid.
        let conditional = try Preflop(root: root)
        try conditional.advance("Raise to 2.5bb"); try conditional.advance("Raise to 8.5bb")
        let conditionalChart = try conditional.currentChart()!
        assert(conditionalChart.frequencies["22"]![conditionalChart.actions.firstIndex(of: "Call")!] == 1)
        assert(conditionalChart.frequencies["72o"]!.reduce(0, +) == 0)
        let importedRoot = home.appendingPathComponent("preflop")
        // Written for Sui by us: full-range percentages count combos, not grid cells,
        // and use current reach where supplied (also needed for postflop blockers).
        var summary = Chart(source: "fixture", spot: opening.spot, note: "", actions: ["Raise", "Fold"], frequencies: ["AA": [1, 0], "AKo": [0, 1], "72o": [0, 0]])
        assert(abs(summary.actionBreakdown[0] - 1.0 / 3) < 1e-9)
        summary.comboWeights = ["AA": 1.5, "AKo": 12]
        assert(abs(summary.actionBreakdown[0] - 1.0 / 9) < 1e-9)
        for count in 3...9 {
            for opener in 0..<(count - 1) {
                for defender in (opener + 1)..<count {
                    let hand = try Preflop(root: importedRoot, players: count, stakes: "NL50")
                    for _ in 0..<opener { try hand.advance("Fold") }
                    let opening = try hand.currentChart()!
                    let raiseIndex = opening.actions.firstIndex(where: { $0.hasPrefix("Raise") })!
                    if count == 6 && opener == 0 { assert(abs(opening.frequencies["77"]![raiseIndex] - 0.366638277) < 1e-9) }
                    if count == 9 && opener == 0 { assert(abs(opening.frequencies["AJo"]![raiseIndex] - 0.476068871) < 1e-9) }
                    try hand.advance(opening.actions.first(where: { $0.hasPrefix("Raise") })!)
                    for _ in (opener + 1)..<defender { try hand.advance("Fold") }
                    let response = try hand.currentChart()!
                    if response.actions.contains("Call") {
                        let flat = try Preflop(root: importedRoot, players: count, stakes: "NL50")
                        for _ in 0..<opener { try flat.advance("Fold") }
                        try flat.advance(opening.actions.first(where: { $0.hasPrefix("Raise") })!)
                        for _ in (opener + 1)..<defender { try flat.advance("Fold") }
                        try flat.advance("Call"); assert(flat.finished)
                        let bridge = try flat.handoff(); assert(bridge.ipSeat != bridge.oopSeat)
                    }
                    try hand.advance(response.actions.first(where: { $0.hasPrefix("Raise") })!)
                    for _ in 0..<3 where !hand.finished {
                        let decision = try hand.currentChart()!
                        for weights in decision.frequencies.values { assert(weights.reduce(0, +) == 0 || abs(weights.reduce(0, +) - 1) < 0.000001) }
                        if let raise = decision.actions.first(where: { $0.hasPrefix("Raise") || $0 == "All-in" }) { try hand.advance(raise) }
                        else { try hand.advance("Call") }
                    }
                    assert(hand.finished && hand.ending != nil)
                }
            }
        }
        for first in ["Limp", "Raise to 2.5bb"] {
            let hu = try Preflop(root: importedRoot, players: 2, stakes: "NL50")
            assert(hu.actor == "SB")
            let huOpen = try hu.currentChart()!
            assert(abs(huOpen.frequencies["A2s"]![huOpen.actions.firstIndex(of: "Limp")!] - 0.56) < 1e-9)
            assert(abs(huOpen.actionBreakdown[huOpen.actions.firstIndex(of: "Limp")!] - 0.171) < 0.001)
            try hu.advance(first)
            _ = try hu.currentChart()
            try hu.advance(first == "Limp" ? "Check" : "Call")
            assert(hu.finished)
            let bridge = try hu.handoff()
            assert(bridge.oopSeat == "BB" && bridge.ipSeat == "SB")
            assert(bridge.pot == (first == "Limp" ? 2 : 5))
            let raisedHU = try Preflop(root: importedRoot, players: 2, stakes: "NL50")
            try raisedHU.advance(first)
            while !raisedHU.finished {
                let next = try raisedHU.currentChart()!
                try raisedHU.advance(next.actions.first(where: { $0.hasPrefix("Raise") || $0 == "All-in" }) ?? "Call")
            }
            assert(raisedHU.ending?.contains("All-in") == true)
        }
        print("Preflop checks passed: 2–9 players, source ranges, conditional mixes, HU order, raises and called shoves.")
        if CommandLine.arguments.contains("--preflop") { return }
        if CommandLine.arguments.contains("--sizes") {
            // Written for Sui by us: verify the reduced tree and stack-dependent shoves.
            let input = try PostflopInput(board: "Qs,8d,7h,2c,3s", pot: "6.5", stack: "20.5", ip: "T9s", oop: "JTs,43s")
            for player in ["ip", "oop"] {
                for street in ["flop", "turn", "river"] {
                    for action in ["bet", "raise", "donk"] {
                        assert(input.script().contains("set_bet_sizes \(player),\(street),\(action),33.333333,150\n"))
                    }
                }
            }
            assert(!input.script().contains(",allin"))
            assert(input.raiseLimit == 2 && input.script().contains("set_raise_limit 3\nbuild_tree"))
            let output = FileManager.default.temporaryDirectory.appendingPathComponent("sui-sizes-" + UUID().uuidString)
            let hand = try solvePostflop(input, home: home, output: output, timeout: 120)
            let rootLabels = hand.actions.map(hand.label)
            assert(hand.actions.count == 3 && hand.actions.contains("CHECK"))
            for size in defaultPostflopBetSizes { assert(rootLabels.contains(where: { $0.hasPrefix("Bet \(size.title) pot ·") })) }
            assert(!rootLabels.contains(where: { $0.hasPrefix("All-in") }))
            let bet = hand.actions.first { hand.label($0).hasPrefix("Bet 1/3 pot ·") }!
            try hand.advance(bet)
            let responseLabels = hand.actions.map(hand.label)
            assert(hand.actions.count == 4 && hand.actions.contains("CALL") && hand.actions.contains("FOLD"))
            for size in defaultPostflopBetSizes { assert(responseLabels.contains(where: { $0.hasPrefix("Raise \(size.title) pot ·") })) }
            let raise = hand.actions.first { hand.label($0).hasPrefix("Raise 1/3 pot ·") }!
            let beforeRaise = hand.pot
            let raiseAmount = Double(raise.split(separator: " ")[1])!
            try hand.advance(raise)
            assert(abs(hand.pot - beforeRaise - (6.5 / 3 + (6.5 + 2 * 6.5 / 3) / 3)) < 0.00001)
            let legal = hand.actions.filter { $0.hasPrefix("RAISE ") }.compactMap { Double($0.split(separator: " ")[1]) }
            let minimum = 2 * (raiseAmount - 6.5 / 3)
            assert(legal.allSatisfy { $0 >= minimum - 0.00001 || abs($0 - hand.remaining[hand.node.player!]) < 0.00001 })
            let shove = hand.actions.first { hand.label($0).hasPrefix("All-in") }!
            try hand.advance(shove); try hand.advance("CALL")
            assert(hand.ending?.contains("All-in called") == true)
            assert(abs(hand.pot - 47.5) < 0.00001 && hand.remaining.allSatisfy { abs($0) < 0.00001 })
            // One capped size, both capped, and a short all-in below the minimum bet.
            for stack in [8.25, 1.5, 0.5] {
                let short = try PostflopInput(board: "Qs,8d,7h,2c,3s", pot: "6.5", stack: String(stack), ip: "T9s", oop: "JTs,43s")
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("sui-sizes-" + UUID().uuidString)
                let capped = try solvePostflop(short, home: home, output: output, timeout: 120)
                let labels = capped.actions.map(capped.label)
                assert(capped.actions.count == (stack > 6.5 / 3 ? 3 : 2))
                assert(labels.filter { $0.hasPrefix("All-in") }.count == 1)
                assert(!labels.contains(where: { $0.hasPrefix("Bet 1.5x") }))
                let shove = capped.actions.first { capped.label($0).hasPrefix("All-in") }!
                assert(abs(Double(shove.split(separator: " ")[1])! - stack) < 0.00001)
                try capped.advance(shove); try capped.advance("CALL")
                assert(capped.remaining.allSatisfy { abs($0) < 0.00001 })
                assert(abs(capped.pot - (6.5 + 2 * stack)) < 0.00001)
            }
            // Select every option, then remove all fractional sizes for an all-in-only tree.
            for selection in [PostflopBetSize.allCases, [.quarter, .twoThirds, .threeQuarters, .triple], [.allin]] {
                var custom = input
                custom.betSizes = selection
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("sui-custom-sizes-" + UUID().uuidString)
                let solved = try solvePostflop(custom, home: home, output: output, timeout: 120)
                let labels = solved.actions.map(solved.label)
                assert(solved.actions.count == selection.count + 1)
                for size in selection {
                    assert(labels.contains { $0.hasPrefix(size == .allin ? "All-in" : "Bet \(size.title) pot ·") })
                }
                assert(labels.contains(where: { $0.hasPrefix("All-in") }) == selection.contains(.allin))
                let saved = try JSONDecoder().decode(PostflopInput.self, from: Data(contentsOf: output.appendingPathComponent("setup.json")))
                assert(saved.betSizes == selection)
            }
            var customTurn = try PostflopInput(board: "Qs,8d,7h,2c", pot: "6.5", stack: "8.25", ip: "T9s", oop: "JTs,43s")
            customTurn.betSizes = [.quarter, .allin]
            customTurn.storageBudgetGiB = 16
            customTurn.raiseLimit = 1
            let customOutput = FileManager.default.temporaryDirectory.appendingPathComponent("sui-carry-sizes-" + UUID().uuidString)
            let customHand = try solvePostflop(customTurn, home: home, output: customOutput, timeout: 120)
            try customHand.advance("CHECK"); try customHand.advance("CHECK")
            let customRiver = try customHand.nextStreetInput("3s")
            assert(customRiver.betSizes == customTurn.betSizes)
            assert(customRiver.storageBudgetGiB == 16)
            assert(customRiver.raiseLimit == 1)
            assert(customRiver.actionHistory == customHand.actionHistory)
            assert(customRiver.actionHistory.map { $0.street } == ["Turn", "Turn"])
            var alternateRiver = customRiver
            alternateRiver.betSizes = [.twoThirds, .triple]
            let alternateOutput = FileManager.default.temporaryDirectory.appendingPathComponent("sui-street-sizes-" + UUID().uuidString)
            let alternateHand = try solvePostflop(alternateRiver, home: home, output: alternateOutput, timeout: 120)
            assert(alternateHand.actions.map(alternateHand.label).contains { $0.hasPrefix("Bet 2/3 pot") })
            assert(alternateHand.actionHistory == customHand.actionHistory)
            assert(alternateHand.betSizes == [.twoThirds, .triple])
            // Traverse actual exported river trees and verify every raise branch.
            func verifyRaiseCap(_ node: SolverNode, raises: Int, cap: Int) -> Int {
                var maximum = raises
                for action in node.actions ?? [] {
                    let nextCount = raises + (action.hasPrefix("RAISE ") ? 1 : 0)
                    assert(nextCount <= cap)
                    maximum = max(maximum, nextCount)
                    if let child = node.childrens?[action] { maximum = max(maximum, verifyRaiseCap(child, raises: nextCount, cap: cap)) }
                }
                return maximum
            }
            for cap in 0...2 {
                var cappedInput = input
                cappedInput.raiseLimit = cap
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("sui-raise-cap-" + UUID().uuidString)
                let cappedHand = try solvePostflop(cappedInput, home: home, output: output, timeout: 120)
                assert(verifyRaiseCap(cappedHand.node, raises: 0, cap: cap) == cap)
                assert(cappedHand.raiseLimit == cap)
                let saved = try JSONDecoder().decode(PostflopInput.self, from: Data(contentsOf: output.appendingPathComponent("setup.json")))
                assert(saved.raiseLimit == cap)
                try cappedHand.advance(cappedHand.actions.first(where: { $0.hasPrefix("BET ") })!)
                assert(cappedHand.actions.contains("CALL") && cappedHand.actions.contains("FOLD"))
                assert(cappedHand.actions.contains(where: { $0.hasPrefix("RAISE ") }) == (cap > 0))
            }
            print("Postflop sizing passed: two sizes, stack-capped/deduplicated shoves, legal raises and pot/stack accounting.")
            return
        }
        let input = try PostflopInput(board: "Qs,8d,7h,2c", pot: "4", stack: "10", ip: "T9s", oop: "JTs,43s")
        // Written for Sui by us: guard the interactive target and its progress label.
        assert(input.script().contains("set_accuracy 2\n"))
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("sui-flow-" + UUID().uuidString)
        _ = try solvePostflop(input, home: home, output: output, timeout: 120)
        let post = try Postflop(input: input, output: output)
        assert(post.actor == "OOP")
        assert(post.actions == ["CHECK", "BET 1.333333", "BET 6.000000"])
        assert(post.label("BET 6.000000").hasPrefix("Bet 1.5x pot"))
        assert(post.label("BET 10.000000").hasPrefix("All-in"))
        let namedInput = try PostflopInput(board: "Qs,8d,7h,2c", pot: "4", stack: "10", ip: "T9s", oop: "JTs,43s", ipSeat: "BTN", oopSeat: "UTG")
        let named = try Postflop(input: namedInput, output: output)
        assert(named.actor == "UTG")
        try named.advance("BET 6.000000"); assert(named.actor == "BTN")
        try named.advance("FOLD"); assert(named.ending?.contains("UTG wins") == true)
        let chart = try post.currentChart()!
        assert(abs(chart.frequencies["JTs"]!.reduce(0,+) - 1) < 0.001)
        assert(chart.frequencies["AA"]!.reduce(0,+) == 0)
        try post.advance("BET 6.000000")
        assert(post.actor == "IP" && post.pot == 10 && post.remaining == [10,4])
        try post.advance("RAISE 10.000000")
        assert(post.pot == 20 && post.actions == ["CALL", "FOLD"])
        try post.advance("CALL")
        assert(post.ending != nil && post.pot == 24 && post.remaining == [0,0])
        assert(post.actionHistory.map { $0.kind } == ["Bet", "All-in", "Call"])
        assert(post.actionHistory.map { $0.amountBB! } == [6, 10, 4])
        assert(!post.needsCard && post.nextCards.isEmpty)
        do { _ = try post.nextStreetInput("3s"); fatalError("Dealt after all-in") } catch {}
        var street = try Postflop(input: input, output: output)
        try street.advance("CHECK"); try street.advance("CHECK")
        assert(street.needsCard && !street.nextCards.contains("Qs"))
        street = try solvePostflop(street.nextStreetInput("3s"), home: home, output: output.appendingPathComponent("river"), timeout: 120)
        assert(street.board.count == 5 && street.actor == "OOP")
        assert(street.actionHistory.count == 2 && street.actionHistory.allSatisfy { $0.street == "Turn" && $0.kind == "Check" })
        _ = try street.currentChart()
        try street.advance("CHECK"); try street.advance("CHECK")
        assert(street.ending?.contains("showdown") == true)
        assert(street.actionHistory.map { $0.street } == ["Turn", "Turn", "River", "River"])
        let called = try Postflop(input: input, output: output)
        try called.advance("BET 6.000000"); try called.advance("CALL")
        let continuation = try called.nextStreetInput("3s")
        assert(continuation.pot == 16 && continuation.stack == 4)
        assert(continuation.ip.keys.allSatisfy { $0.count == 4 && !comboCards($0).contains("3s") })
        assert(called.board.count == 4) // Preparing a solve does not mutate the previous street.
        let lowWeight = PostflopInput(board: input.board + ["3s"], pot: 4, stack: 10,
            ip: ["9cTc": 1, "9dTd": 0.0001], oop: ["JcQc": 1, "JhQh": 0.2], seats: ["BTN", "UTG"])
        let lowOutput = output.appendingPathComponent("low-weight")
        let low = try solvePostflop(lowWeight, home: home, output: lowOutput, timeout: 120)
        try low.advance("CHECK")
        assert(low.node.strategy!.strategy.keys.map(comboKey).contains("9dTd"))
        let folded = try Postflop(input: input, output: output)
        try folded.advance("BET 6.000000"); try folded.advance("FOLD")
        assert(folded.ending?.contains("OOP wins") == true)
        assert(!folded.needsCard && folded.nextCards.isEmpty)
        do { _ = try folded.nextStreetInput("3s"); fatalError("Dealt after fold") } catch {}
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("sui-shove-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
        for name in ["UTG_100bb.txt", "UTG_100bb_MP_Call.txt"] {
            try "AA".write(to: fixture.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let shove = try Preflop(root: fixture)
        try shove.advance("Raise to 100bb"); try shove.advance("Call")
        assert(shove.finished && shove.allin == Set([0,1]) && shove.ending != nil)
        do { _ = try shove.handoff(); fatalError("Flop after preflop all-in") } catch {}
        try "Iter: 11\nTotal exploitability 1.25 precent\nIter: 21".write(to: fixture.appendingPathComponent("solver.log"), atomically: true, encoding: .utf8)
        assert(solverProgress(at: fixture).contains("Iteration 11 / 200"))
        assert(solverProgress(at: fixture).contains("1.250%"))
        // Written for Sui by us: the loading view must match the new solve target.
        assert(solverProgress(at: fixture).contains("target 2%"))
        do { _ = try PostflopInput(board: "As,As,2c", pot: "4", stack: "10", ip: "AA", oop: "KK"); fatalError("Duplicate board accepted") } catch {}
        if CommandLine.arguments.contains("--handoff") {
            // A narrow, low-SPR preflop fixture exercises the entire bridge without
            // running a large 100bb chart solve as a regression check.
            let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("sui-handoff-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
            try "T9s".write(to: fixture.appendingPathComponent("UTG_90.0bb.txt"), atomically: true, encoding: .utf8)
            try "JTs,43s".write(to: fixture.appendingPathComponent("UTG_90.0bb_BB_Call.txt"), atomically: true, encoding: .utf8)
            for seat in ["MP", "CO", "BTN", "SB"] {
                try "AA".write(to: fixture.appendingPathComponent("UTG_90.0bb_\(seat)_FOLD.txt"), atomically: true, encoding: .utf8)
            }
            let bridged = try Preflop(root: fixture)
            try bridged.advance("Raise to 90.0bb")
            for _ in 0..<4 { _ = try bridged.currentChart(); try bridged.advance("Fold") }
            try bridged.advance("Call")
            let bridge = try bridged.handoff()
            assert(bridge.pot == 180.5 && bridge.stack == 10 && bridge.oopSeat == "BB")
            let solved = try solvePostflop(bridge.input(flop: "Qs,8d,7h"), home: home, output: fixture.appendingPathComponent("solve"), timeout: 180)
            assert(solved.actor == "BB")
            _ = try solved.currentChart()
            try solved.advance("BET 10.000000"); assert(solved.actor == "UTG")
            try solved.advance("CALL")
            assert(solved.ending?.contains("All-in called") == true && solved.pot == 200.5)
            print("Preflop → carried ranges/pot/stacks → real flop solve → called all-in passed.")
        }
        if CommandLine.arguments.contains("--flop") {
            let flopInput = try PostflopInput(board: "Qs,8d,7h", pot: "4", stack: "10", ip: "T9s", oop: "JTs,43s")
            let flopOutput = FileManager.default.temporaryDirectory.appendingPathComponent("sui-flop-" + UUID().uuidString)
            var flop = try solvePostflop(flopInput, home: home, output: flopOutput, timeout: 180)
            try flop.advance("CHECK"); try flop.advance("CHECK"); assert(flop.needsCard)
            flop = try solvePostflop(flop.nextStreetInput("2c"), home: home, output: flopOutput.appendingPathComponent("turn"), timeout: 120); _ = try flop.currentChart()
            try flop.advance("CHECK"); try flop.advance("CHECK"); assert(flop.needsCard)
            flop = try solvePostflop(flop.nextStreetInput("3s"), home: home, output: flopOutput.appendingPathComponent("river"), timeout: 120); _ = try flop.currentChart()
            try flop.advance("CHECK"); try flop.advance("CHECK"); assert(flop.ending != nil)
            print("Real flop → turn → river → showdown passed. Artifacts: \(flopOutput.path)")
        }
        print("Flow smoke passed: UTG/raise/call/fold transitions, turn order, all-in accounting, next card, showdown, range averages.")
    }
}
