import AppKit

// An in-window overlay: background clicks cannot reach the range grid or toolbar.
class RangeOverlay: NSView {
    let panel=NSStackView()
    let message=NSTextField(labelWithString: "")
    override var acceptsFirstResponder: Bool { true }
    init(title: String) {
        super.init(frame: .zero)
        let blur=NSVisualEffectView()
        blur.blendingMode = .withinWindow; blur.material = .hudWindow; blur.state = .active
        blur.translatesAutoresizingMaskIntoConstraints=false; addSubview(blur)
        NSLayoutConstraint.activate([blur.leadingAnchor.constraint(equalTo: leadingAnchor),blur.trailingAnchor.constraint(equalTo: trailingAnchor),blur.topAnchor.constraint(equalTo: topAnchor),blur.bottomAnchor.constraint(equalTo: bottomAnchor)])
        panel.orientation = .vertical; panel.alignment = .leading; panel.spacing=18
        panel.edgeInsets=NSEdgeInsets(top: 24,left: 24,bottom: 24,right: 24)
        panel.wantsLayer=true; panel.layer?.backgroundColor=NSColor.windowBackgroundColor.cgColor
        panel.layer?.cornerRadius=14; panel.layer?.borderWidth=1; panel.layer?.borderColor=NSColor.separatorColor.cgColor
        panel.translatesAutoresizingMaskIntoConstraints=false; addSubview(panel)
        NSLayoutConstraint.activate([panel.centerXAnchor.constraint(equalTo: centerXAnchor),panel.centerYAnchor.constraint(equalTo: centerYAnchor),panel.widthAnchor.constraint(equalToConstant: 460)])
        let heading=NSTextField(labelWithString: title); heading.font = .systemFont(ofSize: 20,weight: .semibold)
        panel.addArrangedSubview(heading)
        message.font = .systemFont(ofSize: 12); message.textColor = .secondaryLabelColor
        message.setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    func present(in content: NSView) {
        translatesAutoresizingMaskIntoConstraints=false; content.addSubview(self)
        NSLayoutConstraint.activate([leadingAnchor.constraint(equalTo: content.leadingAnchor),trailingAnchor.constraint(equalTo: content.trailingAnchor),topAnchor.constraint(equalTo: content.topAnchor),bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        window?.makeFirstResponder(self)
    }
    @objc func dismiss() { removeFromSuperview() }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    @discardableResult func buttons(apply: NSButton) -> NSButton {
        panel.addArrangedSubview(message)
        let cancel=NSButton(title: "Cancel",target: self,action: #selector(dismiss))
        cancel.keyEquivalent="\u{1b}"; apply.keyEquivalent="\r"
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
final class RangeMixEditor: RangeOverlay, NSTextFieldDelegate {
    private var fields=[NSTextField]()
    private var categories=[Int]()
    private let pie=RangePie()
    private let apply=NSButton(title: "Apply",target: nil,action: nil)
    private let onApply: ([Double]) throws -> Void
    init(hand: String, mix: [Double], options: [(category: Int, label: String, enabled: Bool)], onApply: @escaping ([Double]) throws -> Void) {
        self.onApply=onApply
        super.init(title: hand)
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
    @objc private func commit() {
        guard let mix=mix else { return }
        do { try onApply(mix); dismiss() }
        catch { message.stringValue=String(describing: error); message.textColor = .systemOrange }
    }
}
final class RangeNameEditor: RangeOverlay {
    let name=NSTextField(string: "")
    private let onSave: (String) throws -> Void
    init(value: String, onSave: @escaping (String) throws -> Void) {
        self.onSave=onSave
        super.init(title: "Save range")
        name.stringValue=value; name.placeholderString="Range name"
        name.widthAnchor.constraint(equalToConstant: 412).isActive=true
        name.setAccessibilityLabel("Range name"); panel.addArrangedSubview(name)
        let save=NSButton(title: "Save",target: self,action: #selector(commit))
        let cancel=buttons(apply: save)
        name.nextKeyView=save; save.nextKeyView=cancel; cancel.nextKeyView=name
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    @objc private func commit() {
        do { try onSave(name.stringValue); dismiss() }
        catch { message.stringValue=String(describing: error); message.textColor = .systemOrange }
    }
}
