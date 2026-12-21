import AppKit

// Exercise the desktop's archive, autosave, explicit save and cache-hit paths
// with one short-stack line. All writes are isolated from the user's library.
@main struct SolveStorageChecks {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("sui-storage-" + UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let home = URL(fileURLWithPath: CommandLine.arguments[1])
        let cache = SolveCache(directory: temp.appendingPathComponent("strategies"))
        let store = HandStudyStore(directory: temp.appendingPathComponent("hands"))
        let desktop = Desktop(root: home.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake"),
                              spots: [], initial: nil, remainder: "fold", raiseBB: nil,
                              solveCache: cache, studyStore: store)
        desktop.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 900),
                                  styleMask: [.titled], backing: .buffered, defer: false)
        desktop.mode.addItems(withTitles: ["Preflop", "Postflop"])
        desktop.mode.selectItem(at: 1)
        desktop.tableSize.addItem(withTitle: "6"); desktop.tableSize.lastItem?.tag = 6
        desktop.stakesPicker.addItems(withTitles: ["NL50", "NL500", "Unraked"])
        desktop.configureSolverSettings()
        desktop.raiseLimitPicker.selectItem(at: 0)
        desktop.storageBudget.stringValue = "0.5"
        for button in desktop.betSizeButtons {
            button.state = PostflopBetSize.allCases[button.tag] == .third ? .on : .off
        }
        if !desktop.lowMemoryEnabled { assert(desktop.commands.execute(.lowMemory)) }
        func solve(_ input: PostflopInput, next: Bool) throws -> Postflop {
            try desktop.beginSolve(input, nextStreet: next)
            let deadline = Date().addingTimeInterval(45)
            while desktop.busy && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.025))
            }
            guard !desktop.busy, let post = desktop.postflop, post.board == input.board else {
                throw Failure("Solve failed: " + desktop.source.stringValue)
            }
            return post
        }
        func fileSize(_ file: URL) throws -> Int {
            try file.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        }
        func packageFiles() throws -> [String:String] {
            var snapshot = [String:String]()
            for entry in try cache.entries() {
                for file in try fm.contentsOfDirectory(at: entry.directory, includingPropertiesForKeys: nil) {
                    let attrs = try fm.attributesOfItem(atPath: file.path)
                    snapshot[file.path] = try SolveCache.digest(file: file) + "/" +
                        String(describing: attrs[.systemFileNumber]!) + "/" +
                        String((attrs[.modificationDate] as! Date).timeIntervalSince1970)
                }
            }
            return snapshot
        }
        func save(_ name: String) throws {
            desktop.saveStudy()
            let editor = desktop.window.contentView!.subviews.compactMap { $0 as? RangeNameEditor }.last!
            editor.name.stringValue = name
            editor.saveShortcut?()
            assert(editor.superview == nil, editor.message.stringValue)
            let hands = try store.entries()
            assert(hands.count == 1 && hands[0].name == name)
        }
        let initial = try PostflopInput(board: "Qs,8d,7h", pot: "6", stack: "4", ip: "T9s", oop: "JTs,43s")
        var input = initial
        var packageBytes = 0
        for street in 3...5 {
            let post = try solve(input, next: street != 3)
            let entries = try cache.entries()
            assert(entries.count == street - 2 && post.input.lowMemory == true)
            let entry = entries.first { $0.manifest.input.board == post.board }!
            let log = try String(contentsOf: entry.directory.appendingPathComponent("solver.log"), encoding: .utf8)
            assert(log.contains("SUI_ITERATION: ") && !log.contains("SUI_PREVIEW: "))
            let files = try fm.contentsOfDirectory(at: entry.directory, includingPropertiesForKeys: nil)
            assert(Set(files.map(\.lastPathComponent)) == ["setup.json","manifest.json","input.txt","solver.log","result.json"])
            let result = try Data(contentsOf: entry.directory.appendingPathComponent("result.json"))
            var decisions = 0, deals = 0
            func inspect(_ node: [String:Any]) {
                assert(node["dealcards"] == nil, "Future card branches were archived")
                if node["node_type"] as? String == "chance_node" {
                    deals += 1
                    assert(node["childrens"] == nil && node["strategy"] == nil && node["deal_number"] as? Int == 0)
                    return
                }
                decisions += 1
                assert(node["strategy"] != nil)
                for child in (node["childrens"] as? [String:[String:Any]] ?? [:]).values { inspect(child) }
            }
            inspect(try JSONSerialization.jsonObject(with: result) as! [String:Any])
            assert(decisions > 1 && (street == 5 ? deals == 0 : deals > 0))
            let size = try files.map(fileSize).reduce(0,+)
            packageBytes += size
            print("Board \(post.board.joined()) decisions=\(decisions) chance=\(deals) result=\(result.count) package=\(size) iterations=\(entry.manifest.quality.iterations ?? 0)")
            let before = try packageFiles()
            for _ in 0..<2 {
                try post.advance("CHECK")
                try desktop.persistStudy()
            }
            assert(try! packageFiles() == before)
            if street < 5 { input = try post.nextStreetInput(street == 3 ? "2c" : "3s") }
        }
        let before = try packageFiles()
        try save("Storage test")
        try save("Storage test renamed")
        let hand = try store.entries()[0]
        assert(try! hand.activeLine().map { $0.input.board.count } == [3,4,5])
        let record = store.directory.appendingPathComponent(hand.id.uuidString + ".json")
        let handBytes = try fileSize(record)
        assert(!(try! String(contentsOf: record, encoding: .utf8)).contains("\"childrens\""))
        try desktop.openStudy(hand)
        assert(desktop.postflop?.ending != nil)
        for street in [3,4,5] {
            desktop.rewind(to: street)
            assert(desktop.postflop?.board.count == street)
        }
        assert(try! packageFiles() == before)
        desktop.chooseSolveExit = { _ in .discard }
        desktop.mode.selectItem(at: 1); desktop.changeMode()
        _ = try solve(initial, next: false)
        assert(try! store.entries().count == 2)
        assert(try! packageFiles() == before)
        desktop.window.close()
        print("Storage passed. Three packages=\(packageBytes) bytes, hand=\(handBytes) bytes, total=\(packageBytes + handBytes) bytes. Strategy packages unchanged after actions, save, rename, reopen and cache hit.")
    }
}
