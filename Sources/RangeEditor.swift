import AppKit

enum DraftExitChoice {
    case save, discard, cancel
    static func ask(_ title: String) -> DraftExitChoice {
        let alert = NSAlert(); alert.messageText = title
        alert.addButton(withTitle: "Save"); alert.addButton(withTitle: "Discard"); alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }
}

// An in-window overlay: background clicks cannot reach the range grid or toolbar.
class RangeOverlay: NSView {
    let panel=NSStackView()
    let message=NSTextField(labelWithString: "")
    let heading = NSTextField(labelWithString: "")
    var canUndoRangeEdit: Bool { false }
    var canRedoRangeEdit: Bool { false }
    func undoRangeEdit() {}
    func redoRangeEdit() {}
    var chooseDraftExit: (String) -> DraftExitChoice = DraftExitChoice.ask
    private weak var previousFocus: NSResponder?
    var saveShortcut: (() -> Void)?
    var loadShortcut: (() -> Void)?
    var hasUnsavedChanges: Bool { false }
    func saveDraftForExit(completion: @escaping (Bool) -> Void) { completion(false) }
    override var acceptsFirstResponder: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return super.performKeyEquivalent(with: event) }
        if event.keyCode == 53, flags.isEmpty,
           superview?.subviews.compactMap({ $0 as? RangeOverlay }).last === self,
           let grid = window?.firstResponder as? Grid, grid.clearHandSelection() { return true }
        if key == "z" && (flags == .command || flags == [.command,.shift]) {
            guard superview?.subviews.compactMap({ $0 as? RangeOverlay }).last === self else { return false }
            let redo = flags.contains(.shift)
            if let text = window?.firstResponder as? NSTextView, text.isEditable {
                if redo { if text.undoManager?.canRedo == true { text.undoManager?.redo() } }
                else if text.undoManager?.canUndo == true { text.undoManager?.undo() }
            } else if redo { redoRangeEdit() } else { undoRangeEdit() }
            return true
        }
        guard flags == .command, key == "s" || key == "o" else { return super.performKeyEquivalent(with: event) }
        // Only the top overlay owns these keys, including when a text field is focused.
        guard superview?.subviews.compactMap({ $0 as? RangeOverlay }).last === self else { return false }
        if key == "s" { saveShortcut?() } else { loadShortcut?() }
        return true
    }
    init(title: String, width: CGFloat = 460) {
        super.init(frame: .zero)
        let blur=NSVisualEffectView()
        blur.blendingMode = .withinWindow; blur.material = .hudWindow; blur.state = .active
        blur.translatesAutoresizingMaskIntoConstraints=false; addSubview(blur)
        NSLayoutConstraint.activate([blur.leadingAnchor.constraint(equalTo: leadingAnchor),blur.trailingAnchor.constraint(equalTo: trailingAnchor),blur.topAnchor.constraint(equalTo: topAnchor),blur.bottomAnchor.constraint(equalTo: bottomAnchor)])
        panel.orientation = .vertical; panel.alignment = .leading; panel.spacing=18
        panel.edgeInsets=NSEdgeInsets(top: 24,left: 24,bottom: 24,right: 24)
        panel.wantsLayer=true; panel.layer?.backgroundColor=SuiStyle.panel.cgColor
        panel.layer?.cornerRadius=14; panel.layer?.borderWidth=1; panel.layer?.borderColor=SuiStyle.rule.cgColor
        panel.translatesAutoresizingMaskIntoConstraints=false; addSubview(panel)
        NSLayoutConstraint.activate([panel.centerXAnchor.constraint(equalTo: centerXAnchor),panel.centerYAnchor.constraint(equalTo: centerYAnchor),panel.widthAnchor.constraint(equalToConstant: width)])
        heading.stringValue = title; heading.font = .systemFont(ofSize: 20,weight: .semibold)
        panel.addArrangedSubview(heading)
        message.font = .systemFont(ofSize: 12); message.textColor = .secondaryLabelColor
        message.setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    func present(in content: NSView) {
        if let text = content.window?.firstResponder as? NSTextView, text.isFieldEditor { previousFocus = text.delegate as? NSResponder }
        else { previousFocus = content.window?.firstResponder }
        translatesAutoresizingMaskIntoConstraints=false; content.addSubview(self)
        NSLayoutConstraint.activate([leadingAnchor.constraint(equalTo: content.leadingAnchor),trailingAnchor.constraint(equalTo: content.trailingAnchor),topAnchor.constraint(equalTo: content.topAnchor),bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        window?.makeFirstResponder(self)
        SuiCommands.refreshButtons(in: content)
    }
    @objc func dismiss() { requestDismiss { _ in } }
    func requestDismiss(completion: @escaping (Bool) -> Void) {
        guard hasUnsavedChanges else { dismissWithoutPrompt(); completion(true); return }
        switch chooseDraftExit("Save range changes?") {
        case .save: saveDraftForExit(completion: completion)
        case .discard: dismissWithoutPrompt(); completion(true)
        case .cancel: completion(false)
        }
    }
    func dismissWithoutPrompt() {
        let content = superview, host = window
        removeFromSuperview()
        if let focus = previousFocus as? NSView, focus.window === host { host?.makeFirstResponder(focus) }
        else if let overlay = content?.subviews.compactMap({ $0 as? RangeOverlay }).last { host?.makeFirstResponder(overlay) }
        else { host?.makeFirstResponder(nil) }
        if let content = content { SuiCommands.refreshButtons(in: content) }
    }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    @discardableResult func buttons(apply: NSButton) -> NSButton {
        panel.addArrangedSubview(message)
        let cancel=NSButton(title: "Cancel",target: self,action: #selector(dismiss))
        cancel.keyEquivalent="\u{1b}"; apply.keyEquivalent="\r"
        let activate = { [weak apply] in if apply?.isEnabled == true { apply?.performClick(nil) } }
        if apply.title == "Load" { loadShortcut = activate } else { saveShortcut = activate }
        let row=NSStackView(views: [cancel,apply]); row.spacing=10
        panel.addArrangedSubview(row)
        return cancel
    }
}
final class RangePie: NSView {
    var labels=[String]()
    var values=[Double]() { didSet { needsDisplay=true } }
    override func draw(_ dirtyRect: NSRect) {
        let center=NSPoint(x: bounds.midX,y: bounds.midY), radius=min(bounds.width,bounds.height)/2-2
        NSColor(calibratedWhite: 0.2,alpha: 1).setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 2,dy: 2)).fill()
        let scale=max(1,values.reduce(0,+)); var angle: CGFloat=90
        for (index,value) in values.enumerated() where value>0 {
            let end=angle-CGFloat(value/scale)*360
            let path=NSBezierPath(); path.move(to: center)
            path.appendArc(withCenter: center,radius: radius,startAngle: angle,endAngle: end,clockwise: true)
            path.close(); color(labels[index]).setFill(); path.fill(); angle=end
        }
    }
}
// Reuses the old heading + following gap as a fixed viewport. Long summaries
// shrink and wrap; extreme selections scroll inside it without resizing the panel.
final class RangeSelectionTitle: NSScrollView {
    private let text = NSTextView()
    let summary: String
    private var displaySummary: String { summary.replacingOccurrences(of: "–", with: "\u{2060}–\u{2060}") }
    init(selection: Set<String>, height: CGFloat) {
        summary = compactHandSelection(selection)
        super.init(frame: NSRect(x: 0,y: 0,width: 412,height: height))
        drawsBackground = false; hasVerticalScroller = true; autohidesScrollers = true; scrollerStyle = .overlay
        text.isEditable = false; text.isSelectable = true; text.drawsBackground = false
        text.textContainerInset = .zero; text.textContainer?.lineFragmentPadding = 0
        text.textContainer?.widthTracksTextView = true; text.isVerticallyResizable = true
        text.textColor = .labelColor; text.string = displaySummary
        documentView = text; toolTip = summary
        widthAnchor.constraint(equalToConstant: 412).isActive = true
        heightAnchor.constraint(equalToConstant: height).isActive = true
        setAccessibilityElement(true); setAccessibilityLabel(summary)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func layout() {
        super.layout()
        let width = max(1,contentSize.width), height = max(1,contentSize.height)
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byWordWrapping
        var chosen = NSFont.systemFont(ofSize: 9,weight: .semibold)
        var textHeight: CGFloat = 0
        for size in stride(from: 20, through: 9, by: -1) {
            let font = NSFont.systemFont(ofSize: CGFloat(size),weight: .semibold)
            let measured = (displaySummary as NSString).boundingRect(with: NSSize(width: width,height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin,.usesFontLeading], attributes: [.font: font,.paragraphStyle: paragraph]).height
            chosen = font; textHeight = ceil(measured) + 2
            if textHeight <= height { break }
        }
        text.font = chosen; text.defaultParagraphStyle = paragraph
        text.frame = NSRect(x: 0,y: 0,width: width,height: max(height,textHeight))
    }
}

final class RangeMixEditor: RangeOverlay, NSTextFieldDelegate {
    private var fields=[NSTextField]()
    private var categories=[Int]()
    private let pie=RangePie()
    private let apply=NSButton(title: "Apply",target: nil,action: nil)
    private let onApply: ([Double]) throws -> Void
    private let originalMix: [Double]
    override var hasUnsavedChanges: Bool { mix != originalMix }
    init(hand: String, selection: Set<String>? = nil, mix: [Double], options: [(category: Int, label: String, enabled: Bool)], onApply: @escaping ([Double]) throws -> Void) {
        self.onApply=onApply; self.originalMix = mix.map { (Double(String(format: "%.8g", $0 * 100)) ?? 0) / 100 }
        super.init(title: hand)
        let titleHeight = heading.intrinsicContentSize.height + panel.spacing
        let title = RangeSelectionTitle(selection: selection ?? [hand], height: titleHeight)
        panel.removeArrangedSubview(heading); heading.removeFromSuperview()
        panel.insertArrangedSubview(title, at: 0); panel.setCustomSpacing(0, after: title)
        pie.widthAnchor.constraint(equalToConstant: 152).isActive=true
        pie.heightAnchor.constraint(equalToConstant: 152).isActive=true
        let rows=NSStackView(); rows.orientation = .vertical; rows.alignment = .leading; rows.spacing=10
        pie.labels=options.map { $0.label }
        for option in options {
            let i=option.category
            categories.append(i)
            let dot=NSTextField(labelWithString: "●"); dot.textColor=color(option.label)
            let title=NSTextField(labelWithString: option.label); title.widthAnchor.constraint(equalToConstant: 54).isActive=true
            let field=NSTextField(string: String(format: "%.8g",mix[i]*100))
            field.widthAnchor.constraint(equalToConstant: 65).isActive=true
            field.alignment = .right; field.isEnabled=option.enabled; field.delegate=self
            field.setAccessibilityLabel(option.label+" percentage")
            if !option.enabled { field.toolTip="Unavailable at this decision" }
            fields.append(field)
            let row=NSStackView(views: [dot,title,field,NSTextField(labelWithString: "%")]); row.spacing=6
            rows.addArrangedSubview(row)
        }
        let body=NSStackView(views: [pie,rows]); body.spacing=28; body.alignment = .centerY
        panel.addArrangedSubview(body)
        apply.target=self; apply.action=#selector(commit)
        let cancel=buttons(apply: apply)
        let focus=fields.filter { $0.isEnabled } + [apply,cancel]
        for i in focus.indices { focus[i].nextKeyView=focus[(i+1)%focus.count] }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func present(in content: NSView) {
        super.present(in: content)
        if let field=fields.first(where: { $0.isEnabled }) { window?.makeFirstResponder(field); field.selectText(nil) }
    }
    private var mix: [Double]? {
        let numbers=fields.map { Double($0.stringValue) }
        guard numbers.allSatisfy({ $0 != nil && $0!.isFinite && $0!>=0 && $0!<=100 }) else { return nil }
        var result=[Double](repeating: 0,count: 4)
        for (category,number) in zip(categories,numbers) { result[category]=number!/100 }
        return result
    }
    func controlTextDidChange(_ obj: Notification) { refresh() }
    private func refresh() {
        let values=mix
        pie.values=values.map { mix in categories.map { mix[$0] } } ?? fields.map { max(0,min(100,Double($0.stringValue) ?? 0))/100 }
        let valid=values.map { abs($0.reduce(0,+)-1)<0.000001 } ?? false
        apply.isEnabled=valid
        message.stringValue=values.map { String(format: "Total %.4g%%",$0.reduce(0,+)*100)+(valid ? "" : " · must equal 100%") } ?? "Enter percentages from 0 to 100"
        message.textColor=valid ? .secondaryLabelColor : .systemOrange
        pie.setAccessibilityElement(true); pie.setAccessibilityLabel(message.stringValue)
    }
    @objc private func commit() { saveDraftForExit { _ in } }
    override func saveDraftForExit(completion: @escaping (Bool) -> Void) {
        do {
            guard let mix = mix else { throw Failure("Enter valid percentages") }
            try PreflopRangeProfile.validateMix(mix)
            try onApply(mix); dismissWithoutPrompt(); completion(true)
        } catch { message.stringValue = String(describing: error); message.textColor = .systemOrange; completion(false) }
    }
}
final class RangeNameEditor: RangeOverlay {
    let name=NSTextField(string: "")
    private let onSave: (String) throws -> Void
    var onFinish: ((Bool) -> Void)?
    private var saved = false
    init(value: String, title: String = "Save range", onSave: @escaping (String) throws -> Void) {
        self.onSave=onSave
        super.init(title: title)
        name.stringValue=value; name.placeholderString = title == "Save solve" ? "Solve name" : "Range name"
        name.widthAnchor.constraint(equalToConstant: 412).isActive=true
        name.setAccessibilityLabel(title == "Save solve" ? "Solve name" : "Range name"); panel.addArrangedSubview(name)
        let save=NSButton(title: "Save",target: self,action: #selector(commit))
        let cancel=buttons(apply: save)
        name.nextKeyView=save; save.nextKeyView=cancel; cancel.nextKeyView=name
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func dismissWithoutPrompt() {
        super.dismissWithoutPrompt()
        let callback = onFinish; onFinish = nil; callback?(saved)
    }
    override func saveDraftForExit(completion: @escaping (Bool) -> Void) {
        let previous = onFinish
        onFinish = { saved in previous?(saved); completion(saved) }
        commit()
    }
    @objc private func commit() {
        do { try onSave(name.stringValue); saved = true; dismissWithoutPrompt() }
        catch { message.stringValue=String(describing: error); message.textColor = .systemOrange }
    }
}
