import AppKit

@main struct RangeSelectionChecks {
    static func main() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1000,height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        let grid = Grid(frame: NSRect(x: 0,y: 0,width: 520,height: 520))
        window.contentView!.addSubview(grid); grid.allowsGroupSelection = true
        func event(_ type: NSEvent.EventType, _ index: Int, shift: Bool = false, control: Bool = false, point: NSPoint? = nil) -> NSEvent {
            let point = point ?? NSPoint(x: CGFloat(index % 13) * 40 + 20,y: CGFloat(index / 13) * 40 + 20)
            var flags: NSEvent.ModifierFlags = []
            if shift { flags.insert(.shift) }; if control { flags.insert(.control) }
            return NSEvent.mouseEvent(with: type, location: grid.convert(point,to: nil), modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func drag(_ from: Int, _ to: Int, shift: Bool = false) {
            grid.mouseDown(with: event(.leftMouseDown,from,shift: shift))
            grid.mouseDragged(with: event(.leftMouseDragged,to,shift: shift))
            grid.mouseUp(with: event(.leftMouseUp,to,shift: shift))
        }
        func click(_ index: Int, shift: Bool = false) {
            grid.mouseDown(with: event(.leftMouseDown,index,shift: shift)); grid.mouseUp(with: event(.leftMouseUp,index,shift: shift))
        }
        var cycles = [(String,Set<String>)](), edits = [(String,Set<String>)]()
        grid.onCycle = { cycles.append(($0,grid.selectedHands)) }
        grid.onEdit = { edits.append(($0,grid.selectedHands)) }
        drag(0,14)
        let square: Set<String> = ["AA","AKs","AKo","KK"]
        assert(grid.selectedHands == square && cycles.isEmpty)
        click(0)
        assert(cycles.count == 1 && cycles[0].0 == "AA" && cycles[0].1 == square)
        grid.rightMouseDown(with: event(.rightMouseDown,14))
        assert(edits[0].1 == square)
        grid.mouseDown(with: event(.leftMouseDown,0,control: true))
        assert(edits.count == 2 && edits[1].1 == square)
        click(28,shift: true)
        assert(grid.selectedHands == square.union(["QQ"]) && cycles.count == 1)
        drag(55,42,shift: true)
        assert(grid.selectedHands == square.union(["QQ"]).union(rectangularHands(from: 55,through: 42)))
        drag(55,42)
        assert(grid.selectedHands == rectangularHands(from: 42,through: 55))
        grid.mouseDown(with: event(.leftMouseDown,0))
        let outside = event(.leftMouseDragged,0,point: NSPoint(x: 9999,y: 9999))
        grid.mouseDragged(with: outside); grid.mouseUp(with: outside)
        assert(grid.selectedHands == Set(hands) && cycles.count == 1)
        click(0)
        assert(cycles.count == 2) // The full selection still edits as a group.
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        grid.keyDown(with: escape)
        assert(grid.selectedHands.isEmpty && cycles.count == 2)
        click(28)
        assert(grid.selectedHands == ["QQ"] && cycles.count == 3)
        drag(0,14)
        click(28)
        assert(grid.selectedHands.isEmpty && cycles.count == 3)
        click(28)
        assert(grid.selectedHands == ["QQ"] && cycles.count == 4)
        drag(0,14)
        grid.rightMouseDown(with: event(.rightMouseDown,28))
        assert(grid.selectedHands.isEmpty && edits.count == 2)
        drag(0,14)
        grid.mouseDown(with: event(.leftMouseDown,28,control: true))
        assert(grid.selectedHands.isEmpty && edits.count == 2)
        drag(0,14)
        drag(28,42)
        assert(grid.selectedHands == rectangularHands(from: 28,through: 42) && cycles.count == 4)
        grid.isPreview = true; click(0); assert(cycles.count == 4)
        grid.isPreview = false; grid.frame.size.width = 13; click(0); assert(cycles.count == 4)
        grid.frame.size.width = 520
        assert(rectangularHands(from: -1,through: 14).isEmpty)
        assert(compactHandSelection(["AKs","AQs","AJs","ATs","AQo","AJo","AA","KK","QQ"]) == "AKs–ATs, AQo–AJo, AA–QQ")
        assert(compactHandSelection(["AKs","AJs","AA","QQ"]) == "AKs, AJs, AA, QQ")
        assert(compactHandSelection(Set(ranks.map { $0 + $0 })) == "AA–22")

        let overlay = RangeOverlay(title: "Test")
        overlay.frame = window.contentView!.bounds; window.contentView!.addSubview(overlay)
        let localGrid = Grid(frame: NSRect(x: 0,y: 0,width: 412,height: 412))
        overlay.addSubview(localGrid); localGrid.allowsGroupSelection = true; localGrid.selectedHands = square
        window.makeFirstResponder(localGrid)
        assert(overlay.performKeyEquivalent(with: escape))
        assert(localGrid.selectedHands.isEmpty && overlay.superview != nil)
        overlay.removeFromSuperview()

        let solver = URL(fileURLWithPath: CommandLine.arguments[1])
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("sui-group-edit-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let desktop = Desktop(root: solver.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake"), spots: [], initial: nil, remainder: "fold", raiseBB: nil,
                              solveCache: SolveCache(directory: temp.appendingPathComponent("cache")), studyStore: HandStudyStore(directory: temp.appendingPathComponent("hands")))
        desktop.window = window
        desktop.mode.addItems(withTitles: ["Preflop","Postflop"])
        desktop.tableSize.addItem(withTitle: "6 players"); desktop.tableSize.lastItem?.tag = 6
        desktop.stakesPicker.addItems(withTitles: ["NL50","NL500","Unraked"])
        desktop.rangeStore = try PreflopRangeStore(directory: temp)
        let pre = try Preflop(root: solver.appendingPathComponent("preflop"), players: 6, stakes: "NL50")
        desktop.preflop = pre; try pre.beginRangeEdit()
        desktop.grid.allowsGroupSelection = true; desktop.grid.selectedHands = ["AA","AKs","72o"]; desktop.grid.selected = "AA"
        let before = pre.rangeProfiles
        try desktop.performRangeEdit { try pre.setMix([0.2,0,0,0.8],for: desktop.grid.selectedHands) }
        for hand in desktop.grid.selectedHands { assert(try! pre.editableMix(for: hand) == [0.2,0,0,0.8]) }
        assert(desktop.rangeEditHistory.canUndo && pre.hasUnsavedRangeChanges)
        desktop.commands.execute(.editUndo)
        assert(pre.rangeProfiles == before && !pre.hasUnsavedRangeChanges && desktop.rangeEditHistory.canRedo)
        desktop.commands.execute(.editRedo)
        assert(pre.hasUnsavedRangeChanges && (try! pre.editableMix(for: "72o")) == [0.2,0,0,0.8])
        desktop.commands.execute(.editUndo)
        try desktop.performRangeEdit { try pre.cycleHands(desktop.grid.selectedHands,reference: "AA") }
        let cycle = try pre.editableMix(for: "AA")
        assert(try! pre.editableMix(for: "72o") == cycle)
        assert(!desktop.rangeEditHistory.canRedo)
        let unchanged = pre.rangeProfiles
        do { try desktop.performRangeEdit { try pre.setMix([0.5,0,0,0.5],for: ["AA","invalid"]) }; fatalError("Invalid group accepted") } catch {}
        assert(pre.rangeProfiles == unchanged)

        let options = pre.rangeEditorOptions
        let single = RangeMixEditor(hand: "AA",mix: [0.5,0,0,0.5],options: options) { _ in }
        single.present(in: window.contentView!); window.contentView!.layoutSubtreeIfNeeded()
        let singleSize = single.panel.frame.size
        single.dismissWithoutPrompt()
        let many = RangeMixEditor(hand: "AA",selection: Set(hands),mix: [0.5,0,0,0.5],options: options) { _ in }
        many.present(in: window.contentView!); window.contentView!.layoutSubtreeIfNeeded()
        assert(abs(many.panel.frame.height - singleSize.height) < 0.1 && abs(many.panel.frame.width - singleSize.width) < 0.1)
        let title = many.panel.arrangedSubviews[0] as! RangeSelectionTitle
        assert(title.summary == compactHandSelection(Set(hands)) && title.frame.height < 50)
        many.dismissWithoutPrompt()

        let active = ActiveRangesEditor(ranges: ["BB":["AA":1,"KK":1],"UTG":["QQ":1]],players: 6,profiles: [],makePreflop: { _,_ in pre },onSave: { _,_,_,_,_,_ in },onApply: { _ in })
        active.present(in: window.contentView!)
        let activeGrid = active.panel.arrangedSubviews.compactMap { $0 as? Grid }.first!
        activeGrid.selectedHands = square; activeGrid.selected = "AA"; activeGrid.onSelect?("AA")
        activeGrid.onCycle?("AA")
        assert(square.allSatisfy { activeGrid.chart!.frequencies[$0]![0] == 0 })
        assert(active.canUndoRangeEdit)
        active.undoRangeEdit()
        assert(activeGrid.chart!.frequencies["AA"]![0] == 1 && activeGrid.chart!.frequencies["AKs"]![0] == 0)
        active.redoRangeEdit()
        assert(square.allSatisfy { activeGrid.chart!.frequencies[$0]![0] == 0 })
        active.dismissWithoutPrompt(); pre.discardRangeEdit()
        window.close()
        print("Group editing passed: rectangle/additive gestures, group click targets, exact compact notation, batch atomicity, undo/redo branching, fixed editor geometry and player-weight history.")
    }
}
