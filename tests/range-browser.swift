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
        var duplicate = PreflopRangeProfile(scope: .init(players: 6, position: "BB", stakes: "NL50"))
        duplicate.decisions = saved.decisions
        do {
            try store.save(duplicate, name: "Different name")
            fatalError("An identical range was saved with a different name and category")
        } catch let error as Failure {
            assert(error.description == "Identical range with name \"loose limper\" already exists.")
        }
        assert(store.ranges == [renamed])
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
        assert(desktop.commands.execute(.rangeLoad))
        let currentSpot = desktop.window.contentView!.subviews.compactMap { $0 as? RangePresetPicker }.last!
        let currentCategory = currentSpot.categories.item(atRow: currentSpot.categories.selectedRow) as? RangePresetPicker.Category
        assert(currentCategory?.rake == "Unraked" && currentCategory?.players == 9 && currentCategory?.position == "UTG+1")
        assert(currentCategory?.children.isEmpty == true)
        assert(Set(currentSpot.filters.keys) == [.rake, .players, .position])
        assert(currentSpot.ranges.tableColumns.map(\.identifier.rawValue) ==
               ["name", "position", "rake", "players", "created"])
        assert(currentSpot.visibleEntries.isEmpty && currentSpot.message.stringValue == "No saved ranges in this category")
        let showDefaults = findButton(currentSpot, "Show default ranges")!
        assert(showDefaults.state == .off)
        showDefaults.performClick(nil)
        assert(currentSpot.visibleEntries.count == 1 && currentSpot.visibleEntries[0].name == "Blank range")
        currentSpot.ranges.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        showDefaults.performClick(nil)
        assert(currentSpot.visibleEntries.isEmpty && currentSpot.ranges.selectedRow == -1)
        let beforeDefaultLoad = destination.rangeProfiles
        currentSpot.loadShortcut?()
        assert(currentSpot.superview != nil && destination.rangeProfiles == beforeDefaultLoad)
        currentSpot.dismiss()

        let eightMax = try Preflop(root: library, players: 8, stakes: "Unraked")
        desktop.preflop = eightMax; desktop.renderPreflop()
        assert(desktop.commands.execute(.rangeLoad))
        let firstDecision = desktop.window.contentView!.subviews.compactMap { $0 as? RangePresetPicker }.last!
        let firstCategory = firstDecision.categories.item(atRow: firstDecision.categories.selectedRow) as? RangePresetPicker.Category
        assert(firstCategory?.players == 8 && firstCategory?.position == "UTG")
        assert(firstCategory?.children.isEmpty == true)
        firstDecision.dismiss()
        for _ in 0..<3 { try eightMax.advance("Fold") }
        assert(eightMax.actor == "HJ")
        desktop.renderPreflop()
        assert(desktop.commands.execute(.rangeLoad))
        let hj = desktop.window.contentView!.subviews.compactMap { $0 as? RangePresetPicker }.last!
        let hjCategory = hj.categories.item(atRow: hj.categories.selectedRow) as? RangePresetPicker.Category
        assert(hjCategory?.players == 8 && hjCategory?.position == "HJ")
        assert(hjCategory?.children.isEmpty == true)
        hj.dismiss()
        desktop.preflop = destination; desktop.renderPreflop()

        for _ in 0..<2 { try eightMax.advance("Fold") }
        let limped = try Preflop(root: library, players: 8, stakes: "Unraked")
        try limped.setMix([0,0,1,0], for: "AA")
        try limped.advance("Limp")
        for _ in 0..<4 { try limped.advance("Fold") }
        assert(limped.actor == "BTN" && eightMax.actor == "BTN")
        let limpKey = limped.decisionKey
        let openingKey = eightMax.decisionKey
        let longName = "A long saved name that stays fully visible when its abbreviated row is selected"
        var multiple = PreflopRangeProfile(scope: limped.rangeScope!)
        let mix = saved.decisions.values.first!
        multiple.decisions = [openingKey: mix, limpKey: mix]
        let tagLibrary = temp.appendingPathComponent("tag-library")
        try PreflopRangeStore(directory: tagLibrary).save(multiple, name: longName)
        let reloaded = try PreflopRangeStore(directory: tagLibrary).ranges[0]
        assert(reloaded.decisionTags(for: limpKey)?.previousActor == "UTG")
        assert(reloaded.decisionTags(for: limpKey)?.previousAction == .call(toBB: 1))
        assert(reloaded.decisionTags(for: openingKey) == nil)

        try limped.setMix([0,0,0,1], for: "KK")
        try limped.advance("Raise to 2.5bb")
        assert(limped.actor == "UTG" && limped.actionHistory.last?.action == "Fold")
        let facingRaise = PreflopRangeDecisionTags(decisionKey: limped.decisionKey, actingSeat: "UTG")
        assert(facingRaise?.previousActor == "BTN" && facingRaise?.previousAction == .raise(toBB: 2.5))
        assert(PreflopRangeDecisionTags(decisionKey: "UTG_3bb_UTG+1_CALL", actingSeat: "LJ")?.previousAction == .call(toBB: 3))
        assert(PreflopRangeDecisionTags(decisionKey: "SB_ALLIN", actingSeat: "BB")?.previousAction == .allIn)

        let filtered = RangePresetPicker(players: 8, stakes: "Unraked", position: "BTN",
            profiles: [reloaded, renamed], makePreflop: { count, rake in try Preflop(root: library, players: count, stakes: rake) }) { _,_,_,_ in }
        filtered.present(in: desktop.window.contentView!)
        desktop.window.contentView!.layoutSubtreeIfNeeded()
        assert(filtered.visibleEntries.count == 2)
        assert(filtered.visibleEntries.first(where: { $0.key == limpKey })?.decisionTags == reloaded.decisionTags(for: limpKey))
        filtered.ranges.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        assert(filtered.selectedName.stringValue == longName)
        func setFilter(_ field: RangePresetPicker.Field, _ title: String) {
            let popup = filtered.filters[field]!
            popup.selectItem(withTitle: title)
            popup.sendAction(popup.action, to: popup.target)
        }
        setFilter(.position, "CO")
        assert(filtered.visibleEntries.isEmpty)
        assert(filtered.selectedName.stringValue.isEmpty)
        setFilter(.position, "BTN")
        setFilter(.players, "7-max")
        assert(filtered.visibleEntries.isEmpty)
        assert(filtered.filters[.position]?.itemTitles.contains("UTG+1") == false)
        setFilter(.players, "8-max")
        assert(filtered.filters[.position]?.itemTitles.contains("UTG+1") == true)
        setFilter(.rake, "NL50")
        assert(filtered.visibleEntries.isEmpty)
        setFilter(.rake, "Unraked")
        assert(filtered.visibleEntries.count == 2)
        setFilter(.rake, "Any")
        assert(filtered.categories.selectedRow == -1)
        filtered.categories.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        assert(filtered.visibleEntries.count == 3)
        filtered.dismiss()

        var loads=0
        let picker=RangePresetPicker(players: 9,stakes: "Unraked",profiles: [renamed],makePreflop: { count,rake in try Preflop(root: rake == "NL500" ? base.appendingPathComponent("ranges/qb_ranges/100bb 2.5x 500rake") : library,players: count,stakes: rake) }) { mixes,name,profile,key in
            try desktop.applyLoadedRange(mixes,name: name,source: profile,key: key); loads += 1
        }
        picker.present(in: desktop.window.contentView!)
        assert(picker.visibleEntries.count == 1 && picker.visibleEntries[0].profile?.id == saved.id)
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
        desktop.refreshRangePicker(); assert(desktop.saveRangeButton.isHidden && !desktop.rangeMenuCommands.contains(.rangeLoad))
        try destination.setMix([0.1,0.9,0,0],for: "93o")
        desktop.refreshRangePicker(); assert(!desktop.saveRangeButton.isHidden && desktop.commandEnabled(.rangeSave))
        try destination.setMix([0,1,0,0],for: "93o")
        destination.rangeProfiles["UTG+1"]!.name="Different display name"
        desktop.refreshRangePicker(); assert(desktop.saveRangeButton.isHidden && !destination.hasUnsavedRangeChanges)
        desktop.chooseDraftExit = { _ in fatalError("Unmodified imported strategy prompted") }
        desktop.commands.execute(.rangeUse)
        assert(!destination.isEditingRange)
        // Use range keeps the edits and offers Save from the header after advancing.
        try destination.beginRangeEdit()
        try destination.setMix([0.2,0.8,0,0], for: "93o")
        assert(desktop.commands.execute(.rangeUse))
        assert(destination.unsavedRangeSeats == ["UTG+1"])
        assert(!desktop.rangeButton.isHidden && desktop.saveRangeButton.isHidden && desktop.rangeMenuCommands.contains(.rangeSave))
        try destination.advance("Call")
        desktop.renderPreflop()
        assert(desktop.rangeMenuCommands.contains(.rangeSave))
        desktop.chooseRangeEdit = { _ in false }
        assert(desktop.commands.execute(.rangeSave))
        let name = desktop.window.contentView!.subviews.compactMap { $0 as? RangeNameEditor }.last!
        name.name.stringValue = "Edited caller"
        name.saveShortcut?()
        assert(name.superview == nil && destination.unsavedRangeSeats.isEmpty)
        assert(store.ranges.count == 3 && !desktop.rangeMenuCommands.contains(.rangeSave))
        // Sorting works for each displayed key, and selecting a parent includes all positions.
        picker.categories.selectRowIndexes(IndexSet(integer: 0),byExtendingSelection: false)
        assert(picker.visibleEntries.count == 1 && picker.visibleEntries[0].profile?.id == saved.id)
        picker.ranges.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        let defaults = findButton(picker, "Show default ranges")!
        defaults.performClick(nil)
        assert(picker.visibleEntries.contains { $0.scope.stakes == "NL50" } && picker.visibleEntries.contains { $0.scope.stakes == "Unraked" })
        assert(picker.visibleEntries[picker.ranges.selectedRow].profile?.id == saved.id)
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
        assert(localPicker.visibleEntries.isEmpty)
        let table = localPicker.roots.first { $0.rake == "Unraked" }!.children.first { $0.players == 9 }!
        localPicker.categories.selectRowIndexes(IndexSet(integer: localPicker.categories.row(forItem: table)), byExtendingSelection: false)
        let sourceRow=localPicker.visibleEntries.firstIndex { $0.profile?.id == renamed.id }!
        localPicker.ranges.selectRowIndexes(IndexSet(integer: sourceRow),byExtendingSelection: false)
        localPicker.commit()
        assert(findButton(active,"Save range")!.isHidden)
        var finished=false
        active.saveDraftForExit { finished=$0 }
        assert(finished && applied && presetWrites == 0 && active.superview == nil)
        // Applied starting ranges can also be saved from the header later.
        desktop.preflop = nil
        desktop.mode.selectItem(at: 1)
        desktop.oop.stringValue = "AA"
        desktop.ip.stringValue = "KK"
        assert(desktop.commands.execute(.rangeEdit))
        let weights = desktop.window.contentView!.subviews.compactMap { $0 as? ActiveRangesEditor }.last!
        assert(findButton(weights, "Load range") == nil)
        let weightGrid = weights.panel.arrangedSubviews.compactMap { $0 as? Grid }.first!
        weightGrid.selected = "AQs"
        weightGrid.selectedHands = ["AQs"]
        weightGrid.onSelect?("AQs")
        weightGrid.onCycle?("AQs")
        findButton(weights, "Apply")!.performClick(nil)
        assert(weights.superview == nil && desktop.rangeMenuCommands.contains(.rangeSave))
        assert(desktop.commands.execute(.rangeSave))
        let weightsName = desktop.window.contentView!.subviews.compactMap { $0 as? RangeNameEditor }.last!
        weightsName.name.stringValue = "Starting range"
        weightsName.saveShortcut?()
        assert(weightsName.superview == nil && !desktop.rangeMenuCommands.contains(.rangeSave))
        assert(store.ranges.last?.decisions[""]?["AQs"] == [0,0,0,1])
        print("Range browser passed: position folders, hidden opponent tags, full names, defaults, cross-position loading, dirty-only Save, date compatibility and sorting.")
    }
}
