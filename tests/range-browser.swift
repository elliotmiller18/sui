import AppKit

@main struct RangeBrowserChecks {
    static func main() throws {
        _ = NSApplication.shared
        let base=URL(fileURLWithPath: CommandLine.arguments[1])
        let library=base.appendingPathComponent("preflop")
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent("sui-browser-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let store=try PreflopRangeStore(directory: temp.appendingPathComponent("ranges"))
        let source=try Preflop(root: library,players: 9,stakes: "Unraked")
        try source.beginRangeEdit(); try source.setMix([0,0,1,0],for: "93o")
        let saved=try store.save(source.activeProfile!,name: "limper")
        let created=saved.createdAt
        let renamed=try store.save(saved,name: "loose limper")
        assert(renamed.createdAt == created)
        // Older libraries decode without fabricating a creation date.
        let encoded=try JSONEncoder().encode(saved)
        var object=try JSONSerialization.jsonObject(with: encoded) as! [String:Any]
        object.removeValue(forKey: "createdAt")
        let legacy=try JSONDecoder().decode(PreflopRangeProfile.self,from: JSONSerialization.data(withJSONObject: object))
        assert(legacy.createdAt == nil)
        let desktop=Desktop(root: base.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake"),spots: [],initial: nil,remainder: "fold",raiseBB: nil,
                            solveCache: SolveCache(directory: temp.appendingPathComponent("cache")),studyStore: HandStudyStore(directory: temp.appendingPathComponent("studies")))
        desktop.window=NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1180,height: 900),styleMask: [.titled],backing: .buffered,defer: false)
        desktop.mode.addItems(withTitles: ["Preflop","Postflop"])
        desktop.tableSize.addItem(withTitle: "9-max"); desktop.tableSize.lastItem?.tag=9
        desktop.stakesPicker.addItems(withTitles: ["NL50","NL500","Unraked"]); desktop.stakesPicker.selectItem(at: 2)
        desktop.rangeStore=store
        let destination=try Preflop(root: library,players: 9,stakes: "Unraked")
        // Use a real opening raise so the imported limp must become a call.
        try destination.beginRangeEdit(); try destination.setMix([0,0,0,1],for: "AA")
        let opener=try store.save(destination.activeProfile!,name: "opener")
        try destination.finishRangeEdit(opener); try destination.advance("Raise to 2.5bb")
        assert(destination.actor == "UTG+1")
        desktop.preflop=destination; desktop.renderPreflop()
        assert(desktop.commandEnabled(.rangeLoad) && !desktop.commandEnabled(.rangeSave))
        var loads=0
        let picker=RangePresetPicker(players: 9,stakes: "Unraked",profiles: [renamed],makePreflop: { count,rake in try Preflop(root: rake == "NL500" ? base.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake") : library,players: count,stakes: rake) }) { mixes,name,profile,key in
            try desktop.applyLoadedRange(mixes,name: name,source: profile,key: key); loads += 1
        }
        picker.present(in: desktop.window.contentView!)
        assert(picker.visibleEntries.contains { $0.profile?.id == saved.id })
        // Parents include descendants, and source position never limits destination use.
        let unraked=picker.roots.first { $0.rake == "Unraked" }!
        let nine=unraked.children.first { $0.players == 9 }!
        let utg=nine.children.first { $0.position == "UTG" }!
        picker.categories.selectRowIndexes(IndexSet(integer: picker.categories.row(forItem: utg)),byExtendingSelection: false)
        assert(picker.visibleEntries.allSatisfy { $0.scope.stakes == "Unraked" && $0.scope.players == 9 && $0.scope.position == "UTG" })
        let row=picker.visibleEntries.firstIndex { $0.profile?.id == saved.id }!
        picker.ranges.selectRowIndexes(IndexSet(integer: row),byExtendingSelection: false)
        picker.commit()
        assert(loads == 1 && picker.superview == nil)
        assert(!destination.isEditingRange && !destination.hasUnsavedRangeChanges)
        assert((try! destination.editableMix(for: "93o")) == [0,1,0,0])
        assert(destination.activeProfile?.scope.position == "UTG+1")
        assert(store.ranges.count == 2 && store.ranges.first { $0.id == saved.id } == renamed)
        assert(desktop.commandEnabled(.rangeLoad) && !desktop.commandEnabled(.rangeSave))
        // Editing is explicit; only real changes expose save. Metadata and tiny
        // roundoff changes cannot manufacture an unsaved strategy.
        try destination.beginRangeEdit()
        desktop.refreshRangePicker(); assert(desktop.saveRangeButton.isHidden && !desktop.loadRangesButton.isHidden)
        try destination.setMix([0.1,0.9,0,0],for: "93o")
        desktop.refreshRangePicker(); assert(!desktop.saveRangeButton.isHidden && desktop.commandEnabled(.rangeSave))
        try destination.setMix([0,1,0,0],for: "93o")
        destination.rangeProfiles["UTG+1"]!.name="Different display name"
        desktop.refreshRangePicker(); assert(desktop.saveRangeButton.isHidden && !destination.hasUnsavedRangeChanges)
        desktop.chooseDraftExit = { _ in fatalError("Unmodified imported strategy prompted") }
        desktop.commands.execute(.rangeUse)
        assert(!destination.isEditingRange)
        // Sorting works for each displayed key, and selecting a parent includes all positions.
        picker.categories.selectRowIndexes(IndexSet(integer: 0),byExtendingSelection: false)
        assert(picker.visibleEntries.contains { $0.scope.stakes == "NL50" } && picker.visibleEntries.contains { $0.scope.stakes == "Unraked" })
        for key in ["name","rake","players","position","created"] {
            picker.ranges.sortDescriptors=[NSSortDescriptor(key: key,ascending: false)]
            assert(!picker.visibleEntries.isEmpty)
        }
        picker.ranges.sortDescriptors=[NSSortDescriptor(key: "created",ascending: false)]
        assert(picker.visibleEntries.first?.profile?.id == saved.id)
        // Loading into the starting-player editor is reusable too: closing with
        // Save applies the loaded weights without requiring another preset name.
        var presetWrites=0, applied=false
        let active=ActiveRangesEditor(ranges: ["BB":["AA":1]],players: 9,stakes: "Unraked",profiles: [renamed],
            makePreflop: { count,rake in try Preflop(root: library,players: count,stakes: rake) },
            onSave: { _,_,_,_,_,_ in presetWrites += 1 },onApply: { _ in applied=true })
        active.present(in: desktop.window.contentView!)
        func findButton(_ view: NSView, _ title: String) -> NSButton? {
            if let button=view as? NSButton, button.title == title { return button }
            return view.subviews.compactMap { findButton($0,title) }.first
        }
        assert(findButton(active,"Save range")!.isHidden)
        findButton(active,"Load range")!.performClick(nil)
        let localPicker=desktop.window.contentView!.subviews.compactMap { $0 as? RangePresetPicker }.last!
        let sourceRow=localPicker.visibleEntries.firstIndex { $0.profile?.id == renamed.id }!
        localPicker.ranges.selectRowIndexes(IndexSet(integer: sourceRow),byExtendingSelection: false)
        localPicker.commit()
        assert(findButton(active,"Save range")!.isHidden)
        var finished=false
        active.saveDraftForExit { finished=$0 }
        assert(finished && applied && presetWrites == 0 && active.superview == nil)
        print("Range browser passed: hierarchy, cross-position raise/call loading without saving, dirty-only Save, source preservation, date compatibility and sorting.")
    }
}
