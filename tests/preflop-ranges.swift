import Foundation
@testable import Sui

@main struct EditableRangeChecks {
    static func main() throws {
        let solver=URL(fileURLWithPath: CommandLine.arguments[1])
        let root=solver.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake")
        let fm=FileManager.default
        let temp=fm.temporaryDirectory.appendingPathComponent("sui-editable-ranges-"+UUID().uuidString)
        try fm.createDirectory(at: temp,withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let invalidLibrary = temp.appendingPathComponent("invalid-action")
        try fm.createDirectory(at: invalidLibrary, withIntermediateDirectories: true)
        try "AA".write(to: invalidLibrary.appendingPathComponent("UTG_CHECK.txt"), atomically: true, encoding: .utf8)
        let invalidAction = try Preflop(root: invalidLibrary)
        do { try invalidAction.advance("Check"); fatalError("Check facing the blind was accepted") }
        catch let error as Failure { assert(error.description == "Cannot check facing a raise") }
        assert(invalidAction.actor == "UTG" && invalidAction.history.isEmpty && invalidAction.pot == 1.5)

        let transaction=try Preflop(root: root)
        let stock=try transaction.currentChart()!
        assert(stock.actions == ["Raise to 2.5bb", "Fold"])
        let foldFile = stock.spot.actions.first { $0.label == "Fold" }!
        let raiseFile = stock.spot.actions.first { $0.label == "Raise to 2.5bb" }!
        let folds = try parseRange(String(contentsOfFile: foldFile.path, encoding: .utf8))
        let raises = try parseRange(String(contentsOfFile: raiseFile.path, encoding: .utf8))
        let mixed = hands.first { (raises[$0] ?? 0) > 0 && (folds[$0] ?? 0) > 0 }!
        let weights = stock.frequencies[mixed]!
        let storedRaise = raises[mixed]!
        let expectedRaise = storedRaise / max(1, storedRaise + folds[mixed]!)
        assert(abs(weights[0] - expectedRaise) < 1e-12)
        assert(abs(weights[1] - (1 - expectedRaise)) < 1e-12)
        assert(stock.spot.actions.map(\.label) == stock.actions)
        try transaction.beginRangeEdit()
        assert(transaction.isEditingRange)
        let cloned=try transaction.currentChart()!
        func segments(_ chart: Chart,_ hand: String) -> [String] {
            zip(chart.actions,chart.frequencies[hand]!).filter { $0.1>0 }.map { "\($0.0):\($0.1)" }
        }
        for hand in hands { assert(segments(stock,hand)==segments(cloned,hand)) }
        let responseOrder=try Preflop(root: solver.appendingPathComponent("preflop"),players: 6,stakes: "NL50")
        assert(try! responseOrder.currentChart()!.actions == stock.actions)
        try responseOrder.advance("Raise to 2.5bb")
        let beforeResponse=try responseOrder.currentChart()!
        assert(beforeResponse.actions.last == "Fold")
        let legacyResponse = try Preflop(root: root)
        try legacyResponse.advance("Raise to 2.5bb")
        assert(try! legacyResponse.currentChart()!.actions.last == "Fold")
        try responseOrder.beginRangeEdit()
        let afterResponse=try responseOrder.currentChart()!
        for hand in hands {
            let before=zip(beforeResponse.actions,beforeResponse.frequencies[hand]!).filter { $0.1>1e-12 }
            let after=zip(afterResponse.actions,afterResponse.frequencies[hand]!).filter { $0.1>1e-12 }
            assert(before.map { $0.0 }==after.map { $0.0 })
            for (a,b) in zip(before,after) { assert(abs(a.1-b.1)<1e-12) }
        }
        assert(responseOrder.rangeEditorOptions.map { $0.label }.contains("Call"))
        assert(!responseOrder.rangeEditorOptions.map { $0.label }.contains("Limp"))
        responseOrder.discardRangeEdit()
        assert(transaction.rangeEditorOptions.count==3)
        assert(transaction.rangeEditorOptions.map { $0.label }.contains("Limp"))
        assert(!transaction.rangeEditorOptions.map { $0.label }.contains("Call"))
        try transaction.setMix([0.25,0,0,0.75],for: ["AA"])
        do { try transaction.advance("Raise to 2.5bb"); fatalError("Advanced during editing") } catch {}
        transaction.discardRangeEdit()
        assert(!transaction.isEditingRange && transaction.activeProfile==nil)
        assert(try! transaction.currentChart()!.frequencies==stock.frequencies)
        let transactionStore=try PreflopRangeStore(directory: temp.appendingPathComponent("transactions"))
        try transaction.beginRangeEdit()
        try transaction.setMix([0.25,0,0,0.75],for: ["AA"])
        let committed=try transactionStore.save(transaction.activeProfile!,name: "saved")
        try transaction.finishRangeEdit(committed)
        assert(!transaction.isEditingRange)
        try transaction.beginRangeEdit()
        try transaction.setMix([1,0,0,0],for: ["AA"])
        transaction.discardRangeEdit()
        assert(try! transaction.editableMix(for: "AA")==[0.25,0,0,0.75])
        try transaction.beginRangeEdit(clone: true)
        assert(transaction.activeProfile!.id != committed.id)
        transaction.discardRangeEdit()
        assert(transaction.activeProfile!.id==committed.id)
        let pre=try Preflop(root: root)
        let original=try pre.currentChart()!
        let originalMix=try pre.editableMix(for: "AA")
        assert(pre.activeProfile==nil) // Merely opening/cancelling the editor must not create a draft.
        try pre.newProfile()
        assert(try! pre.editableMix(for: "AA")==originalMix)
        for hand in hands { try pre.setMix([1,0,0,0],for: [hand]) }
        try pre.setMix([0.6,0,0,0.4],for: ["72o"])
        try pre.setMix([0,0,0,1],for: ["AA"])
        assert(try! pre.defaultChart()!.frequencies==original.frequencies)
        let savedDraft=pre.activeProfile!
        try pre.newProfile()
        assert(pre.activeProfile!.id != savedDraft.id)
        assert(pre.activeProfile!.decisions==savedDraft.decisions) // New means clone, never blank.
        let store=try PreflopRangeStore(directory: temp)
        let saved=try store.save(pre.activeProfile!,name: "limper")
        assert(try! PreflopRangeStore(directory: temp).matching(saved.scope).first!.decisions==saved.decisions)
        assert(store.matching(PreflopRangeScope(players: 6,position: "HJ",stakes: "NL500")).isEmpty)
        assert(store.matching(PreflopRangeScope(players: 5,position: "UTG",stakes: "NL50")).isEmpty)
        assert(store.matching(PreflopRangeScope(players: 6,position: "UTG",stakes: "NL50")).isEmpty)
        do { try pre.setMix([0.5,0,0,0.6],for: ["AA"]); fatalError("Invalid total accepted") } catch {}
        do { try pre.setMix([Double.nan,0,0,1],for: ["AA"]); fatalError("NaN accepted") } catch {}
        do { try pre.setMix([0,1,0,0],for: ["AA"]); fatalError("Call accepted in unopened pot") } catch {}
        do { try store.save(PreflopRangeProfile(scope: saved.scope),name: "limper"); fatalError("Duplicate name overwrote another profile") } catch {}
        let reopened=try Preflop(root: root)
        try reopened.useProfile(try PreflopRangeStore(directory: temp).matching(saved.scope).first!)
        assert(try! reopened.editableMix(for: "72o")==[0.6,0,0,0.4])
        let other=try Preflop(root: root)
        try other.advance("Raise to 2.5bb")
        do { try other.useProfile(saved); fatalError("Wrong position accepted") } catch {}
        // Edited opening hands must remain in reach on a later decision, even if absent in GTO.
        try pre.advance("Raise to 2.5bb")
        try pre.advance("Raise to 8.5bb")
        assert(pre.actor=="UTG")
        _ = try pre.currentChart()
        try pre.setMix([0.5,0.5,0,0],for: ["72o"])
        try pre.setMix([0,1,0,0],for: ["AA"])
        try pre.advance("Call")
        let handoff=try pre.handoff()
        assert(abs(handoff.oopRange["72o"]!-0.2)<1e-9)
        assert(handoff.oopRange["AA"]==1 && handoff.pot==18.5)
        let input=try handoff.input(flop: "Qs,4h,2c")
        assert(input.oop["72o"]==0.2)
        // Limping is a real CALL token at one BB, with a distinct editable category.
        let limp=try Preflop(root: solver.appendingPathComponent("preflop"),players: 6,stakes: "NL50")
        try limp.newProfile()
        for hand in hands { try limp.setMix([1,0,0,0],for: [hand]) }
        try limp.setMix([0,0,1,0],for: ["AA"])
        try limp.advance("Limp")
        assert(limp.committed[0]==1 && limp.actor=="HJ")
        let headsUp=try Preflop(root: solver.appendingPathComponent("preflop"),players: 2,stakes: "NL50")
        try headsUp.setMix([0,0,1,0],for: ["AA"])
        try headsUp.advance("Limp")
        assert(headsUp.actor=="BB" && headsUp.editableActions==[false,true,false,true])
        assert(headsUp.rangeEditorOptions.map { $0.label }.contains("Check"))
        assert(headsUp.rangeEditorOptions.count==3)
        try headsUp.setMix([0,1,0,0],for: ["KK"])
        let blindChart=try headsUp.currentChart()!
        assert(blindChart.actions.contains("Check") && !blindChart.actions.contains("Fold"))
        try headsUp.advance("Check")
        assert(headsUp.finished && (try! headsUp.handoff()).pot==2)
        // Reverting to GTO does not mutate the source or erase other positions' drafts.
        let toggle=try Preflop(root: root)
        try toggle.cycleHands(["72o"], reference: "72o")
        assert(try! toggle.editableMix(for: "72o")==[0,0,1,0])
        try toggle.useProfile(nil)
        assert(try! toggle.currentChart()!.frequencies==original.frequencies)
        // A saved edited range feeds an actual solver call; all work stays under the test directory.
        func rangeText(_ range: [String: Double]) -> String { range.keys.sorted().map { "\($0):\(range[$0]!)" }.joined(separator: ",") }
        let narrow=try PostflopInput(board: "Qs,4h,2c,8s,9d",pot: String(handoff.pot),stack: "2",ip: rangeText(handoff.ipRange),oop: rangeText(handoff.oopRange))
        let result=try solvePostflop(narrow,home: solver,output: temp.appendingPathComponent("solve"))
        assert(try! result.currentChart() != nil)
        print("Editable ranges passed: cloning, validation, scoped persistence, legal cycling, source preservation, cumulative reach, limp and solver handoff.")
    }
}
