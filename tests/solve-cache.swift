import Foundation

@main struct SolveCacheChecks {
    static func main() throws {
        let fm=FileManager.default
        let temp=fm.temporaryDirectory.appendingPathComponent("sui-cache-check-"+UUID().uuidString)
        try fm.createDirectory(at: temp,withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let cache=SolveCache(directory: temp.appendingPathComponent("library"))
        let input=try PostflopInput(board: "Qs,4h,2c",pot: "6",stack: "10",ip: "KK",oop: "AA")
        let identity=try SolveCache.identity(input: input,engine: "engine-a",options: "baseline")
        var alternate=PostflopInput(board: ["2c","Qs","4h"],pot: 6,stack: 10,
                                   ip: try expandRange(input.ip,board: input.board),oop: try expandRange(input.oop,board: input.board),seats: ["CO","LJ"])
        alternate.storageBudgetGiB=1; alternate.betSizes=Array(input.betSizes.reversed())
        alternate.actionHistory=[HandHistoryAction(street: "Preflop",board: [],seat: "CO",action: "Call",amountBB: 2)]
        let equivalent=try SolveCache.identity(input: alternate,engine: "engine-a",options: "baseline")
        assert(identity==equivalent && (try! identity.key)==(try! equivalent.key))
        assert(identity != (try! SolveCache.identity(input: input,engine: "engine-b",options: "baseline")))
        assert(identity != (try! SolveCache.identity(input: input,engine: "engine-a",options: "memory")))
        // Changing threads must keep matching earlier solves.
        UserDefaults.standard.setVolatileDomain([solverThreadsKey: 1],forName: UserDefaults.argumentDomain)
        assert(solverThreads==1)
        assert(identity==(try! SolveCache.identity(input: input,engine: "engine-a",options: "baseline")))
        UserDefaults.standard.setVolatileDomain([:],forName: UserDefaults.argumentDomain)
        var changed=input; changed.raiseLimit=0
        assert(identity != (try! SolveCache.identity(input: changed,engine: "engine-a",options: "baseline")))
        changed=input; changed.betSizes=[.quarter]
        assert(identity != (try! SolveCache.identity(input: changed,engine: "engine-a",options: "baseline")))
        let output=temp.appendingPathComponent("completed")
        try fm.createDirectory(at: output,withIntermediateDirectories: true)
        let bytes=Data("""
        {"node_type":"action_node","player":1,"actions":["CHECK","BET 2.000000"],"strategy":{"actions":["CHECK","BET 2.000000"],"strategy":{"AsAh":[0.3,0.7]}},"ev":{"AsAh":1.25},"future_action_ev":{"AsAh":[1.1,1.4]}}
        """.utf8)
        try bytes.write(to: output.appendingPathComponent("result.json"))
        try Data("SUI_ITERATION: 11\nIter: 11\nTotal exploitability 3.2 precent\n".utf8).write(to: output.appendingPathComponent("solver.log"))
        let post = try Postflop(input: input, output: output)
        let locked = try post.inputForLock(hand: "AA", mix: [0.3,0.7])
        assert(try! SolveCache.identity(input: locked, engine: "engine-a", options: "baseline") != identity)
        let restored = try JSONDecoder().decode(PostflopInput.self, from: SolveCache.encode(locked))
        assert(restored.nodeLocks == locked.nodeLocks && restored.isLocked)
        let mismatched = try post.inputForLock(hand: "AA", mix: [1,0])
        do { _ = try Postflop(input: mismatched, output: output); fatalError("Mismatched lock accepted") } catch is Failure {}
        let lockedPost = try Postflop(input: restored, output: output)
        assert(try! lockedPost.inputForLock(hand: "AA", mix: nil).script() == input.script())
        try Data(input.script().utf8).write(to: output.appendingPathComponent("input.txt"))
        try SolveCache.encode(input).write(to: output.appendingPathComponent("setup.json"))
        try Data(repeating: 1,count: 1024).write(to: output.appendingPathComponent("state.mmap"))
        try Data().write(to: output.appendingPathComponent("preview.json"))
        try fm.createSymbolicLink(at: output.appendingPathComponent("resources"),withDestinationURL: temp)
        do { _ = try cache.save(input: input,output: output,identity: identity,shouldCancel: { true }); fatalError("Cancelled archive published") } catch is SolverCancelled {}
        assert(try! cache.entries().isEmpty)
        assert(try! fm.contentsOfDirectory(atPath: cache.directory.path).isEmpty)
        let saved=try cache.save(input: input,output: output,identity: identity)
        let reopened=SolveCache(directory: cache.directory)
        assert(try! reopened.matching(identity)?.id==saved.id)
        assert(try! Data(contentsOf: saved.directory.appendingPathComponent("result.json"))==bytes) // Unknown EV fields survive verbatim.
        assert(!fm.fileExists(atPath: saved.directory.appendingPathComponent("state.mmap").path))
        assert(!fm.fileExists(atPath: saved.directory.appendingPathComponent("resources").path))
        assert(!fm.fileExists(atPath: saved.directory.appendingPathComponent("preview.json").path))
        assert(try! reopened.matching(identity,requiring: ["strategy","action-ev"])==nil)
        let future=temp.appendingPathComponent("action-ev.json")
        try Data("{\"by_node\":{\"root\":{\"AsAh\":[1.1,1.4]}}}".utf8).write(to: future)
        do { _ = try reopened.attachArtifact(to: saved.id,kind: "action-ev",version: 1,source: future,metadata: [:]); fatalError("Ambiguous EV reference accepted") } catch {}
        let enriched=try reopened.attachArtifact(to: saved.id,kind: "action-ev",version: 1,source: future,metadata: ["units":"BB","reference":"expected-final-stack","perspective":"acting-player"])
        assert(enriched.id==saved.id && (try! reopened.matching(identity,requiring: ["strategy","action-ev"]))?.id==saved.id)
        assert(try! Data(contentsOf: saved.directory.appendingPathComponent("result.json"))==bytes)
        var turn=PostflopInput(board: input.board+["8d"],pot: 6,stack: 10,ip: input.ip,oop: input.oop,seats: ["IP","OOP"])
        turn.storageBudgetGiB=2
        let turnIdentity=try SolveCache.identity(input: turn,engine: "engine-a",options: "baseline")
        let child=try reopened.save(input: turn,output: output,identity: turnIdentity,parentID: saved.id)
        assert(try! reopened.lineage(of: child).map { $0.id }==[saved.id,child.id])
        let history=StreetSolveHistory()
        history.remember(input,output: saved.directory,owned: false)
        let newFlop=try PostflopInput(board: "Jh,7d,2c",pot: "6",stack: "10",ip: "KK",oop: "AA")
        history.discardDifferentFlop(newFlop)
        assert(fm.fileExists(atPath: saved.directory.path)) // New flops cannot delete study packages.
        let imported=try reopened.importSolve(output)
        assert(imported.manifest.quality.imported)
        assert(try! reopened.matching(imported.manifest.identity)==nil)
        // An in-place edit of the import source must not touch the library.
        let original = output.appendingPathComponent("result.json")
        try Data("modified".utf8).write(to: original)
        try reopened.validate(imported)
        try bytes.write(to: original)
        try Data().write(to: output.appendingPathComponent("stop-request"))
        let stoppedIdentity=try SolveCache.identity(input: input,engine: "stopped-engine",options: "baseline")
        let stopped=try reopened.save(input: input,output: output,identity: stoppedIdentity)
        assert(stopped.manifest.quality.stoppedEarly && (try! reopened.matching(stoppedIdentity))==nil)
        try reopened.validate(stopped) // Still available to study explicitly.
        try Data("damaged".utf8).write(to: saved.directory.appendingPathComponent("result.json"))
        assert(try! reopened.matching(identity)==nil)
        assert(fm.fileExists(atPath: saved.directory.path)) // Never delete a damaged study to recover.
        let partial=temp.appendingPathComponent("partial"); try fm.createDirectory(at: partial,withIntermediateDirectories: true)
        do { _ = try reopened.save(input: input,output: partial,identity: identity); fatalError("Partial solve cached") } catch {}
        let fakeHome=temp.appendingPathComponent("engine"), tables=fakeHome.appendingPathComponent("resources/compairer")
        try fm.createDirectory(at: tables,withIntermediateDirectories: true)
        try Data("engine".utf8).write(to: fakeHome.appendingPathComponent("console_solver"))
        try Data("runtime".utf8).write(to: fakeHome.appendingPathComponent("libomp.dylib"))
        do {
            _ = try reopened.identity(input: input, home: fakeHome)
            fatalError("Engine without lookup data was accepted")
        } catch let error as Failure {
            assert(error.description == "Solver lookup data is missing")
        }
        try Data("table".utf8).write(to: tables.appendingPathComponent("cards.txt"))
        let before=try reopened.identity(input: input,home: fakeHome)
        try Data("new table".utf8).write(to: tables.appendingPathComponent("cards.txt"))
        let after=try reopened.identity(input: input,home: fakeHome)
        assert(before != after)
        // A real solve remains playable after its working directory is deleted.
        let home=URL(fileURLWithPath: CommandLine.arguments[1])
        let river=try PostflopInput(board: "Qs,4h,2c,8d,9s",pot: "6",stack: "2",ip: "KK",oop: "AA")
        let run=temp.appendingPathComponent("real-run")
        let control = SolverControl()
        let played = try solvePostflop(river, home: home, output: run, timeout: 30, control: control, livePreview: true)
        let frame = try Postflop(input: river, output: run, preview: control.takePreview()!)
        assert(try! frame.currentChart()?.comboFrequencies == played.currentChart()?.comboFrequencies)
        assert(control.takePreview() == nil)
        assert(!fm.fileExists(atPath: run.appendingPathComponent("preview.json").path))
        let log = try String(contentsOf: run.appendingPathComponent("solver.log"), encoding: .utf8)
        assert(log.contains("SUI_ITERATION: ") && !log.contains("SUI_PREVIEW: "))
        let realID=try reopened.identity(input: river,home: home)
        let real=try reopened.save(input: river,output: run,identity: realID)
        try fm.removeItem(at: run)
        let fresh=SolveCache(directory: cache.directory)
        let hit=try fresh.matching(realID)!
        assert(hit.id==real.id)
        let model=try Postflop(input: river,output: hit.directory)
        assert(try! model.currentChart() != nil)
        print("Solve cache passed: durable real solves, canonical identity, engine/data invalidation, EV extensions, lineage, import, integrity, stopped/partial results and safe reset.")
    }
}
