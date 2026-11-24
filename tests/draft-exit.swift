import AppKit

@main struct DraftExitChecks {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("sui-draft-check-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let solver = URL(fileURLWithPath: CommandLine.arguments[1])
        let library = solver.appendingPathComponent("preflop")
        let desktop = Desktop(root: solver.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake"), spots: [], initial: nil, remainder: "fold", raiseBB: nil,
                              solveCache: SolveCache(directory: temp.appendingPathComponent("strategies")), studyStore: HandStudyStore(directory: temp.appendingPathComponent("hands")))
        desktop.window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1180,height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        desktop.mode.addItems(withTitles: ["Preflop","Postflop"])
        for count in 2...9 { desktop.tableSize.addItem(withTitle: "\(count)"); desktop.tableSize.lastItem?.tag = count }
        desktop.tableSize.selectItem(withTag: 6)
        desktop.stakesPicker.addItems(withTitles: ["NL50","NL500","Unraked"])
        let store = try PreflopRangeStore(directory: temp.appendingPathComponent("ranges"))
        desktop.chooseRangeEdit = { _ in true }
        desktop.rangeStore = store
        desktop.preflop = try Preflop(root: library, players: 6, stakes: "NL50")
        func beginDirty() throws {
            try desktop.preflop!.beginRangeEdit()
            try desktop.preflop!.setMix([1,0,0,0], for: "AA")
            assert(desktop.preflop!.hasUnsavedRangeChanges)
        }
        func nameEditor(file: StaticString = #file, line: UInt = #line) -> RangeNameEditor {
            guard let editor = desktop.window.contentView!.subviews.compactMap({ $0 as? RangeNameEditor }).last else { fatalError("Expected a Save name editor", file: file, line: line) }
            return editor
        }
        func key(_ value: String) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: desktop.window.windowNumber, context: nil, characters: value, charactersIgnoringModifiers: value, isARepeat: false, keyCode: value == "s" ? 1 : 31)!
        }
        // Entering edit mode without changing data does not cause a false prompt.
        try desktop.preflop!.beginRangeEdit()
        assert(!desktop.preflop!.hasUnsavedRangeChanges)
        desktop.chooseDraftExit = { _ in fatalError("Unchanged editor prompted") }
        var result: Bool?
        desktop.resolveRangeEdits { result = $0 }
        assert(result == true && !desktop.preflop!.isEditingRange)

        // A saved UTG preset can be used unchanged at HJ without another save.
        let reuseStore = try PreflopRangeStore(directory: temp.appendingPathComponent("reuse"))
        let source = try Preflop(root: library, players: 9, stakes: "Unraked")
        try source.beginRangeEdit()
        try source.setMix([0,0,1,0], for: "K8o")
        let loose = try reuseStore.save(source.activeProfile!, name: "loose utg limper")
        let savedLibrary = reuseStore.ranges
        let hj = try Preflop(root: library, players: 9, stakes: "Unraked")
        for _ in 0..<4 { try hj.advance("Fold") }
        assert(hj.actor == "HJ")
        try hj.beginRangeEdit()
        desktop.chooseRangeEdit = { _ in fatalError("Loading or reusing a preset asked for a save target") }
        desktop.preflop = hj
        let loadedMixes = loose.decisions[""]!
        try desktop.performRangeEdit { try hj.importMixes(loadedMixes, name: loose.name, source: loose, sourceKey: "") }
        let imported = hj.rangeProfiles
        assert(!hj.hasUnsavedRangeChanges && desktop.commandEnabled(.rangeUse))
        desktop.undoEdit(redo: false)
        assert(!hj.hasUnsavedRangeChanges)
        desktop.undoEdit(redo: true)
        assert(hj.rangeProfiles == imported && !hj.hasUnsavedRangeChanges)
        desktop.chooseDraftExit = { _ in fatalError("Unmodified imported preset prompted for save") }
        assert(desktop.commands.execute(.rangeUse))
        assert(!hj.isEditingRange && hj.rangeProfiles == imported)
        assert((try! hj.editableMix(for: "K8o")) == [0,0,1,0])
        assert(reuseStore.ranges == savedLibrary)
        assert(try! PreflopRangeStore(directory: temp.appendingPathComponent("reuse")).ranges == savedLibrary)
        // Actual edits still require resolution; reverting to the loaded mix is clean.
        try hj.beginRangeEdit()
        try hj.setMix([1,0,0,0], for: "K8o")
        desktop.chooseDraftExit = { _ in .cancel }
        desktop.commands.execute(.rangeUse)
        assert(hj.isEditingRange && hj.hasUnsavedRangeChanges)
        try hj.setMix([0,0,1,0], for: "K8o")
        desktop.chooseDraftExit = { _ in fatalError("Reverted imported preset prompted") }
        desktop.commands.execute(.rangeUse)
        // Resolve overwrite versus copy only when explicitly saving, and preserve
        // the loaded draft if that choice or the later name dialog is cancelled.
        try hj.beginRangeEdit()
        try hj.setMix([1,0,0,0], for: "K8o")
        let beforeSaveChoice = hj.rangeProfiles
        desktop.chooseRangeEdit = { _ in nil }
        var saveChoiceResult: Bool?
        desktop.presentRangeSave { saveChoiceResult = $0 }
        assert(saveChoiceResult == false && hj.rangeProfiles == beforeSaveChoice && hj.isEditingRange)
        desktop.chooseRangeEdit = { _ in false }
        desktop.presentRangeSave { saveChoiceResult = $0 }
        let copyName = nameEditor()
        assert(copyName.name.stringValue.isEmpty)
        copyName.dismiss()
        assert(hj.rangeProfiles == beforeSaveChoice && hj.hasUnsavedRangeChanges)
        hj.discardRangeEdit()
        desktop.chooseRangeEdit = { _ in true }
        try hj.advance("Limp")
        assert(hj.actionHistory.last?.seat == "HJ")
        assert(reuseStore.ranges == savedLibrary)
        desktop.preflop = try Preflop(root: library, players: 6, stakes: "NL50")

        try beginDirty()
        desktop.chooseDraftExit = { _ in .cancel }
        desktop.resolveRangeEdits { result = $0 }
        assert(result == false && desktop.preflop!.isEditingRange && desktop.preflop!.hasUnsavedRangeChanges)
        assert(!desktop.windowShouldClose(desktop.window))
        desktop.chooseDraftExit = { _ in .discard }
        desktop.resolveRangeEdits { result = $0 }
        assert(result == true && !desktop.preflop!.isEditingRange)
        assert(try! desktop.preflop!.editableMix(for: "AA") == [0,0,0,1])

        // Save must finish naming/writing before resuming the requested action.
        try beginDirty(); desktop.chooseDraftExit = { _ in .save }
        var completions = [Bool]()
        desktop.resolveRangeEdits { completions.append($0) }
        assert(completions.isEmpty)
        let saved = nameEditor()
        assert(saved.performKeyEquivalent(with: key("s")))
        assert(!saved.message.stringValue.isEmpty && completions.isEmpty && desktop.preflop!.isEditingRange)
        saved.name.stringValue = "Saved before leaving"
        assert(saved.performKeyEquivalent(with: key("s")))
        assert(completions == [true] && !desktop.preflop!.isEditingRange && store.ranges.count == 1)
        assert(store.ranges[0].decisions[desktop.preflop!.decisionKey]!["AA"]! == [1,0,0,0])

        try desktop.preflop!.beginRangeEdit()
        try desktop.preflop!.setMix([0,0,0,1], for: "AA")
        completions = []; desktop.resolveRangeEdits { completions.append($0) }
        nameEditor().dismiss()
        assert(completions == [false] && desktop.preflop!.isEditingRange && desktop.preflop!.hasUnsavedRangeChanges)
        desktop.discardRangeChanges()

        // Filesystem failures leave the draft, name editor and pending action intact.
        try desktop.preflop!.beginRangeEdit(); try desktop.preflop!.setMix([1,0,0,0], for: "KK")
        let blocker = temp.appendingPathComponent("not-a-directory")
        try Data().write(to: blocker)
        desktop.rangeStore = try PreflopRangeStore(directory: blocker)
        completions = []; desktop.resolveRangeEdits { completions.append($0) }
        let failed = nameEditor(); failed.name.stringValue = "Cannot write"
        failed.saveShortcut?()
        assert(!failed.message.stringValue.isEmpty && completions.isEmpty && desktop.preflop!.isEditingRange)
        failed.dismiss(); assert(completions == [false])
        desktop.rangeStore = store; desktop.discardRangeChanges()

        // Reset, rake, mode and table cancellation preserve the current hand/configuration.
        try desktop.preflop!.beginRangeEdit(); try desktop.preflop!.setMix([1,0,0,0], for: "KK")
        desktop.chooseDraftExit = { _ in .cancel }
        desktop.commands.execute(.handReset)
        assert(desktop.preflop!.isEditingRange)
        desktop.rakePicker.selectedSegment = 2; desktop.changeRake()
        assert(desktop.rakePicker.selectedSegment == 0 && desktop.preflop!.stakes == "NL50")
        desktop.mode.selectItem(at: 1); desktop.changeMode()
        assert(desktop.mode.indexOfSelectedItem == 0 && desktop.preflop!.isEditingRange)
        desktop.tableSize.selectItem(withTag: 9); desktop.resetHand()
        assert(desktop.tableSize.selectedItem!.tag == 6)
        desktop.commands.execute(.solveLoad)
        assert(desktop.window.contentView!.subviews.compactMap { $0 as? RangeOverlay }.isEmpty)

        // Cancel a close while a name dialog is open: retain that dialog and typed name.
        desktop.presentRangeSave { _ in }
        let existingName = nameEditor(); existingName.name.stringValue = "Keep this name"
        desktop.resolveRangeEdits { result = $0 }
        assert(result == false && existingName.superview != nil && existingName.name.stringValue == "Keep this name")
        desktop.chooseDraftExit = { _ in .save }
        desktop.resolveRangeEdits { result = $0 }
        assert(result == true && existingName.superview == nil && !desktop.preflop!.isEditingRange)

        // A local percentage editor owns Cmd-S with a text field focused; invalid
        // mixes stay open, and clean rounded source frequencies are not dirty.
        let options = [(category: 0,label: "Fold",enabled: true),(category: 1,label: "Call",enabled: false),(category: 2,label: "Limp",enabled: true),(category: 3,label: "Raise",enabled: true)]
        var applied = [[Double]]()
        let rounded = RangeMixEditor(hand: "AA", mix: [0.333333333,0,0,0.666666667], options: options) { applied.append($0) }
        assert(!rounded.hasUnsavedChanges)
        let local = RangeMixEditor(hand: "AA", mix: [1,0,0,0], options: options) { applied.append($0) }
        local.present(in: desktop.window.contentView!)
        func fields(in view: NSView) -> [NSTextField] {
            (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? view.subviews.flatMap { fields(in: $0) }
        }
        let inputs = fields(in: local)
        inputs[0].stringValue = "50"; inputs[3].stringValue = "10"
        local.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        assert(local.hasUnsavedChanges)
        local.chooseDraftExit = { _ in .save }; local.requestDismiss { result = $0 }
        assert(result == false && local.superview != nil && applied.isEmpty)
        inputs[3].stringValue = "50"; local.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        desktop.window.makeFirstResponder(inputs[0])
        assert(desktop.window.performKeyEquivalent(with: key("s")))
        assert(local.superview == nil && applied == [[0.5,0,0,0.5]])

        // Closing a changed starting-range editor saves each changed player,
        // rather than dropping the second player's edits after the first save.
        var presetSeats = [String](), appliedRanges: [String:[String:Double]]?
        let active = ActiveRangesEditor(ranges: ["BB":["AA":1],"UTG":["KK":1]], players: 6, profiles: [], makePreflop: { _,_ in fatalError("Unexpected source load") }, onSave: { seat,_,_,_,_,_ in presetSeats.append(seat) }, onApply: { appliedRanges = $0 })
        active.present(in: desktop.window.contentView!)
        let grid = active.panel.arrangedSubviews.compactMap { $0 as? Grid }.first!
        let player = (active.panel.arrangedSubviews[1] as! NSStackView).arrangedSubviews.first as! NSPopUpButton
        grid.selected = "AKs"; grid.selectedHands = ["AKs"]; grid.onSelect?("AKs"); grid.onCycle?("AKs")
        player.selectItem(withTitle: "UTG"); NSApp.sendAction(player.action!, to: player.target, from: player)
        grid.selected = "AQs"; grid.selectedHands = ["AQs"]; grid.onSelect?("AQs"); grid.onCycle?("AQs")
        assert(active.hasUnsavedChanges)
        active.chooseDraftExit = { _ in .cancel }; active.requestDismiss { result = $0 }
        assert(result == false && active.superview != nil)
        active.chooseDraftExit = { _ in .save }; active.requestDismiss { result = $0 }
        assert(presetSeats.isEmpty && active.superview != nil)
        nameEditor().name.stringValue = "BB preset"; nameEditor().saveShortcut?()
        assert(presetSeats == ["BB"] && active.superview != nil)
        nameEditor().name.stringValue = "UTG preset"; nameEditor().saveShortcut?()
        assert(result == true && active.superview == nil && presetSeats == ["BB","UTG"])
        assert(appliedRanges?["BB"]?["AKs"] == 1 && appliedRanges?["UTG"]?["AQs"] == 1)

        desktop.window.close()
        print("Draft exits passed: clean/dirty detection, Save/Discard/Cancel, failed/cancelled saves, guarded configuration, name preservation, modal shortcuts and both player presets.")
    }
}
