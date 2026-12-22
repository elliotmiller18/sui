import AppKit
import CoreText

// Shared surfaces and typography keep the workspace and its sheets in step.
enum SuiStyle {
    static let background = NSColor(calibratedRed: 0.075, green: 0.085, blue: 0.10, alpha: 1)
    static let panel = NSColor(calibratedRed: 0.105, green: 0.12, blue: 0.14, alpha: 1)
    static let elevated = NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.20, alpha: 1)
    static let rule = NSColor.white.withAlphaComponent(0.08)
    static let accent = NSColor(calibratedRed: 0.85, green: 0.48, blue: 0.32, alpha: 1)
    static func caption(_ title: String) -> NSTextField {
        let field = NSTextField(labelWithString: title)
        field.font = .systemFont(ofSize: 10, weight: .semibold)
        field.textColor = .secondaryLabelColor
        return field
    }
    static func surface(_ view: NSView, radius: CGFloat = 10) {
        view.wantsLayer = true
        view.layer?.backgroundColor = panel.cgColor
        view.layer?.cornerRadius = radius
        view.layer?.borderColor = rule.cgColor
        view.layer?.borderWidth = 1
    }
}

// Native buttons retain keyboard activation and accessibility, with a shared
// full-width treatment instead of unrelated bezels and separate color dots.
final class StrategyActionButton: NSButton {
    override var intrinsicContentSize: NSSize { NSSize(width: 260, height: 38) }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        (isHighlighted ? SuiStyle.elevated.blended(withFraction: 0.12, of: .white)! : SuiStyle.elevated).setFill()
        path.fill()
        color(title).withAlphaComponent(isEnabled ? 1 : 0.5).setFill()
        NSBezierPath(roundedRect: NSRect(x: 12, y: bounds.midY - 5, width: 3, height: 10), xRadius: 1.5, yRadius: 1.5).fill()
        let ink: NSColor = isEnabled ? .labelColor : .secondaryLabelColor
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
        (title as NSString).draw(in: NSRect(x: 25, y: bounds.midY - 8, width: bounds.width - 49, height: 18), withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: ink, .paragraphStyle: paragraph])
        if isEnabled {
            ("›" as NSString).draw(at: NSPoint(x: bounds.width - 22, y: bounds.midY - 10), withAttributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.tertiaryLabelColor])
        }
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke(); path.lineWidth = 2; path.stroke()
        }
    }
}

func color(_ label: String) -> NSColor {
    let text = label.lowercased()
    if text == "unlocked" { return NSColor(calibratedWhite: 0.28, alpha: 1) }
    if text.contains("unassigned") { return NSColor(calibratedWhite: 0.20, alpha: 1) }
    if text.contains("fold") { return NSColor(calibratedRed: 0.26, green: 0.35, blue: 0.45, alpha: 1) }
    // Written for Sui by us: a limp is a passive action, distinct from a raise.
    if text.contains("call") || text.contains("check") || text.contains("limp") { return NSColor(calibratedRed: 0.23, green: 0.53, blue: 0.44, alpha: 1) }
    if text.contains("all-in") { return NSColor(calibratedRed: 0.65, green: 0.23, blue: 0.45, alpha: 1) }
    // Written for Sui by us: progressively deeper reds identify postflop sizes.
    for (size, rgb) in [("1/4 pot", [0.98, 0.60, 0.58]), ("1/3 pot", [0.94, 0.44, 0.42]), ("2/3 pot", [0.87, 0.28, 0.29]), ("3/4 pot", [0.78, 0.20, 0.25]), ("3x pot", [0.37, 0.05, 0.12]), ("1.5x pot", [0.49, 0.08, 0.16]), ("pot", [0.69, 0.15, 0.21])] {
        if text.hasPrefix("bet \(size) ·") || text.hasPrefix("raise \(size) ·") {
            return NSColor(calibratedRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        }
    }
    return SuiStyle.accent
}
final class SeatTile: NSView {
    static let size = NSSize(width: 36, height: 36)
    static let font = NSFont.systemFont(ofSize: 15, weight: .bold)

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.size }

    func show(_ seat: String?, acting: Bool = false) {
        self.seat = seat ?? ""
        isHidden = self.seat.isEmpty
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(acting && !self.seat.isEmpty ? "\(self.seat) to act" : self.seat)
        needsDisplay = true
    }

    private(set) var seat = ""

    override func draw(_ dirtyRect: NSRect) {
        Self.draw(seat, in: bounds, over: window?.backgroundColor ?? SuiStyle.background)
    }

    static func draw(_ seat: String, in rect: NSRect, over surface: NSColor) {
        guard !seat.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        let rgb = surface.usingColorSpace(.sRGB) ?? SuiStyle.background
        let brightness = rgb.redComponent * 0.2126 + rgb.greenComponent * 0.7152 + rgb.blueComponent * 0.0722
        let shade = brightness > 0.35
            ? rgb.blended(withFraction: 0.43, of: .black)
            : rgb.blended(withFraction: 0.15, of: .white)
        (shade ?? rgb).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        let text = NSAttributedString(string: seat.uppercased(), attributes: [.font: font, .foregroundColor: NSColor.white])
        let line = CTLineCreateWithAttributedString(text)
        let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard glyphs.width > 0, glyphs.height > 0 else { return }

        // Keep a common ink height and condense only the labels that need more width.
        let heightScale = (rect.height - 8) / glyphs.height
        let widthScale = min(heightScale, (rect.width - 2) / glyphs.width)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: widthScale, y: -heightScale)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: -glyphs.midX, y: -glyphs.midY)
        CTLineDraw(line, context)
    }
}

// Written for Sui by us: a horizontally scrolling, colored record of the hand.
final class ActionHistoryStrip: NSView {
    private static let actionTop: CGFloat = 18
    private static let actionHeight = SeatTile.size.height + 32
    static let height = actionTop + actionHeight + 4

    var onStreet: ((String) -> Void)?
    var onAction: ((Int) -> Void)?
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        var x: CGFloat = 0, offset = 0
        for group in groups {
            let width = groupWidth(group)
            if point.x >= x && point.x < x + width {
                if (Self.actionTop...Self.actionTop + Self.actionHeight).contains(point.y) {
                    let index = Int((point.x - x) / 80)
                    if group.actions.indices.contains(index), point.x - x - CGFloat(index) * 80 <= 74 {
                        onAction?(offset + index)
                    }
                } else if point.y < Self.actionTop { onStreet?(group.street) }
                return
            }
            x += width; offset += group.actions.count
        }
    }
    private var groups = [(street: String, board: [String], actions: [HandHistoryAction])]()
    override var isFlipped: Bool { true }
    private func groupWidth(_ group: (street: String, board: [String], actions: [HandHistoryAction])) -> CGFloat {
        let title = group.street.uppercased() + "  " + group.board.map(cardDisplay).joined(separator: " ")
        let titleWidth = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .semibold)]).width
        return max(CGFloat(group.actions.count) * 80 - 6, titleWidth) + 18
    }
    func show(_ actions: [HandHistoryAction]) {
        groups = []
        for action in actions {
            if let last = groups.indices.last, groups[last].street == action.street, groups[last].board == action.board {
                groups[last].actions.append(action)
            } else { groups.append((action.street, action.board, [action])) }
        }
        frame = NSRect(x: 0, y: 0, width: max(1, groups.reduce(CGFloat(0)) { $0 + groupWidth($1) }), height: Self.height)
        needsDisplay = true
        let description = actions.map { action -> String in
            let detail = action.action.lowercased().contains("bb") || action.amountText.isEmpty ? action.action : action.action + " · " + action.amountText
            return [action.street, action.seat, detail].joined(separator: " · ")
        }.joined(separator: "\n")
        toolTip = "Click an action to return to its decision. Click a street to rewind.\n" + description
        setAccessibilityElement(true); setAccessibilityLabel("Hand history. " + description)
    }
    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        for group in groups {
            let title = group.street.uppercased() + "  " + group.board.map(cardDisplay).joined(separator: " ")
            suitColoredText(title, font: .systemFont(ofSize: 10, weight: .semibold), rankColor: .secondaryLabelColor).draw(at: NSPoint(x: x, y: 0))
            for (index, action) in group.actions.enumerated() {
                let rect = NSRect(x: x + CGFloat(index) * 80, y: Self.actionTop, width: 74, height: Self.actionHeight)
                let fill = color(action.action)
                fill.setFill(); NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
                let rgb = fill.usingColorSpace(.deviceRGB) ?? fill
                let light = rgb.redComponent * 0.2126 + rgb.greenComponent * 0.7152 + rgb.blueComponent * 0.0722 > 0.62
                let ink: NSColor = light ? .black : .white
                let seatRect = NSRect(x: rect.midX - SeatTile.size.width / 2, y: rect.minY + 2,
                                      width: SeatTile.size.width, height: SeatTile.size.height)
                SeatTile.draw(action.seat, in: seatRect, over: fill)
                let lines: [(String, CGFloat, NSFont)] = [
                    (action.kind, SeatTile.size.height + 2, .systemFont(ofSize: 11, weight: .semibold)),
                    (action.amountText, SeatTile.size.height + 16, .monospacedDigitSystemFont(ofSize: 11, weight: .medium))
                ]
                for (text, offset, font) in lines {
                    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
                    let width = (text as NSString).size(withAttributes: attributes).width
                    (text as NSString).draw(at: NSPoint(x: rect.midX - width / 2, y: rect.minY + offset), withAttributes: attributes)
                }
            }
            x += groupWidth(group)
        }
    }
}
// Give the history the toolbar's remaining width rather than allowing its
// scroll view's fitting size to feed back into the next layout pass.
final class HistoryToolbar: NSStackView {
    init(views: [NSView], history: NSView, spacer: NSView) {
        super.init(frame: .zero)
        orientation = .horizontal; alignment = .centerY; spacing=10; distribution = .fill
        for view in views {
            addArrangedSubview(view)
            let priority: NSLayoutConstraint.Priority=view===history || view===spacer ? .init(1) : .required
            view.setContentHuggingPriority(priority,for: .horizontal)
            if let stack=view as? NSStackView { stack.setHuggingPriority(priority,for: .horizontal) }
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
final class ActionHistoryScrollView: NSScrollView {
    let strip=ActionHistoryStrip()
    private var actions=[HandHistoryAction]()
    private var pendingOffset: CGFloat?
    private var followNewest=false
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        drawsBackground=false; hasHorizontalScroller=true; autohidesScrollers=true; scrollerStyle = .overlay
        documentView=strip
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    func show(_ next: [HandHistoryAction]) {
        let appended=next.count>actions.count && Array(next.prefix(actions.count))==actions
        pendingOffset=next==actions ? contentView.bounds.minX : 0
        followNewest=appended
        actions=next; strip.show(next); needsLayout=true
    }
    override func layout() {
        super.layout()
        let maximum=max(0,strip.frame.width-contentSize.width)
        let desired=followNewest ? maximum : min(maximum,max(0,pendingOffset ?? contentView.bounds.minX))
        pendingOffset=nil; followNewest=false
        if abs(contentView.bounds.minX-desired)>0.01 || contentView.bounds.minY != 0 {
            contentView.scroll(to: NSPoint(x: desired,y: 0))
        }
        reflectScrolledClipView(contentView)
    }
}
// Written for Sui by us: the selected hand mirrors a grid cell; the full range
// uses a proportional bar. Both share the grid's action colors and exact splits.
final class FrequencyView: NSView {
    var actions = [String]()
    var frequencies = [Double]()
    var hand: String?
    var onSuitToggle: (() -> Void)?
    var suitsExpanded = false
    private let suitButton = NSButton(title: "♠", target: nil, action: nil)
    private var unavailable: String?
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureSuitButton()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureSuitButton()
    }
    private func configureSuitButton() {
        suitButton.isBordered = false; suitButton.setButtonType(.toggle)
        suitButton.font = .systemFont(ofSize: 16, weight: .semibold)
        suitButton.attributedTitle = suitColoredText("♠", font: .systemFont(ofSize: 16, weight: .semibold))
        suitButton.target = self; suitButton.action = #selector(toggleSuits)
        suitButton.isHidden = true; addSubview(suitButton)
    }
    @objc private func toggleSuits() { onSuitToggle?() }
    override func layout() {
        super.layout()
        suitButton.frame = NSRect(x: 3, y: 62, width: 20, height: 20)
    }
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: 260, height: hand == nil ? 28 + CGFloat(actions.count) * 19 : (unavailable == nil ? max(84, CGFloat(actions.count) * 19) : 84))
    }
    func show(actions: [String], frequencies: [Double], hand: String? = nil, unavailable: String? = nil) {
        self.actions = actions; self.frequencies = frequencies; self.hand = hand; self.unavailable = unavailable
        suitButton.isHidden = hand == nil || onSuitToggle == nil
        suitButton.state = suitsExpanded ? .on : .off
        suitButton.toolTip = suitsExpanded ? "Hide suit combinations" : "Show suit combinations"
        suitButton.setAccessibilityLabel((suitsExpanded ? "Hide" : "Show") + " suit combinations for " + (hand ?? ""))
        isHidden = false; invalidateIntrinsicContentSize(); needsDisplay = true
        setAccessibilityElement(true)
        setAccessibilityRole(suitButton.isHidden ? .staticText : .group)
        setAccessibilityChildren(suitButton.isHidden ? [] : [suitButton])
        setAccessibilityLabel((hand ?? "Full range") + ": " + (unavailable ?? zip(actions, frequencies).map { "\($0.0) \(String(format: "%.1f", $0.1 * 100)) percent" }.joined(separator: ", ")))
    }
    override func draw(_ dirtyRect: NSRect) {
        let rect = NSRect(x: 0, y: 0, width: hand == nil ? bounds.width : 84, height: hand == nil ? 18 : 84)
        SuiStyle.elevated.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).addClip()
        var x = rect.minX
        for (action, value) in zip(actions, frequencies) {
            color(action).setFill()
            NSRect(x: x, y: rect.minY, width: rect.width * value, height: rect.height).fill()
            x += rect.width * value
        }
        NSGraphicsContext.restoreGraphicsState()
        if let hand = hand {
            let text = suitColoredText(hand, font: .monospacedSystemFont(ofSize: 21, weight: .semibold), dimmed: unavailable != nil)
            let size = text.size()
            text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        }
        if let unavailable = unavailable {
            (unavailable as NSString).draw(in: NSRect(x: 96, y: 25, width: bounds.width - 96, height: 45), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
            return
        }
        let startX: CGFloat = hand == nil ? 0 : 96
        let startY: CGFloat = hand == nil ? 28 : max(0, (84 - CGFloat(actions.count) * 19) / 2)
        for (i, action) in actions.enumerated() {
            guard frequencies.indices.contains(i) else { continue }
            let y = startY + CGFloat(i) * 19
            color(action).setFill(); NSRect(x: startX, y: y + 4, width: 7, height: 7).fill()
            let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
            (action as NSString).draw(in: NSRect(x: startX + 13, y: y, width: bounds.width - startX - 59, height: 17), withAttributes: attributes)
            let percent = String(format: "%.1f%%", frequencies[i] * 100) as NSString
            let size = percent.size(withAttributes: attributes)
            percent.draw(at: NSPoint(x: bounds.width - size.width, y: y), withAttributes: attributes)
        }
    }
}
final class Grid: NSView {
    var isPreview = false { didSet { if isPreview { gesture = nil } } }
    var allowsGroupSelection = false { didSet {
        if !allowsGroupSelection { gesture = nil; selectedHands = [selected] }
    } }
    var selectedHands: Set<String> = ["AKs"] { didSet { needsDisplay = true; updateSelectionAccessibility() } }
    private func updateSelectionAccessibility() {
        if chart == nil { setAccessibilityLabel("No strategy displayed") }
        else if allowsGroupSelection && selectedHands.isEmpty { setAccessibilityLabel("Poker range matrix. No hands selected") }
        else if allowsGroupSelection && selectedHands.count > 1 { setAccessibilityLabel("Poker range matrix. Selected hands: " + compactHandSelection(selectedHands)) }
        else { setAccessibilityLabel("Poker range matrix. Selected hand: " + selected) }
    }
    private struct Gesture {
        let start: NSPoint
        let index: Int
        let base: Set<String>
        let additive: Bool
        let deselectOnly: Bool
        var dragged = false
    }
    private var gesture: Gesture?
    func cancelSelectionGesture() { gesture = nil }
    @discardableResult func clearHandSelection() -> Bool {
        guard allowsGroupSelection, !isPreview, !selectedHands.isEmpty else { return false }
        gesture = nil; selectedHands = []; onSelect?(selected)
        return true
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 && clearHandSelection() { return }
        super.keyDown(with: event)
    }
    override func cancelOperation(_ sender: Any?) {
        if !clearHandSelection() { super.cancelOperation(sender) }
    }
    override var acceptsFirstResponder: Bool { true }
    var workingEdges=[RangeBorderSegment]()
    var pulse: Double=0
    var chart: Chart? { didSet {
        needsDisplay = true
        setAccessibilityElement(true); setAccessibilityRole(.image)
        updateSelectionAccessibility()
    } }
    var selected = "AKs" { didSet {
        needsDisplay = true
        updateSelectionAccessibility()
    } }
    var onSelect: ((String) -> Void)?
    var onEdit: ((String) -> Void)?
    var onCycle: ((String) -> Void)?
    private lazy var handLabels: [[(text: NSAttributedString, size: NSSize)]] = (8...14).map { size in
        let font=NSFont.monospacedSystemFont(ofSize: CGFloat(size),weight: .medium)
        return hands.map { hand in
            let text=NSAttributedString(string: hand,attributes: [.font: font,.foregroundColor: NSColor.white])
            return (text,text.size())
        }
    }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let chart = chart else { return }
        guard let geometry=HandGridGeometry(width: Double(bounds.width),height: Double(bounds.height)) else { return }
        let w=CGFloat(geometry.cellWidth), h=CGFloat(geometry.cellHeight)
        let labels=handLabels[geometry.fontSize-8]
        for (index, hand) in hands.enumerated() {
            let rect = NSRect(x: CGFloat(index % 13) * w + 0.5, y: CGFloat(index / 13) * h + 0.5, width: w - 1, height: h - 1)
            SuiStyle.elevated.setFill(); rect.fill()
            var x = rect.minX
            for (action, frequency) in zip(chart.actions,chart.frequencies[hand] ?? []) where frequency.isFinite && frequency>0 {
                color(action).setFill()
                NSRect(x: x, y: rect.minY, width: rect.width * frequency, height: rect.height).fill()
                x += rect.width * frequency
            }
            if allowsGroupSelection && selectedHands.count > 1 && selectedHands.contains(hand) && !isPreview {
                NSColor.white.withAlphaComponent(0.09).setFill(); rect.fill()
            }
            let label=labels[index]
            label.text.draw(at: NSPoint(x: rect.midX-label.size.width/2,y: rect.midY-label.size.height/2))
            if hand == selected && !isPreview && (!allowsGroupSelection || selectedHands.contains(hand)) {
                NSColor.white.setStroke(); let path = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1)); path.lineWidth = 2; path.stroke()
            }
        }
        if allowsGroupSelection && selectedHands.count > 1 && !isPreview {
            let outline = NSBezierPath(); outline.lineWidth = 2
            for edge in rangeBorderSegments(for: selectedHands) {
                func point(_ x: Int,_ y: Int) -> NSPoint { NSPoint(x: min(bounds.width-1,max(1,CGFloat(x)*w)),y: min(bounds.height-1,max(1,CGFloat(y)*h))) }
                outline.move(to: point(edge.x1,edge.y1)); outline.line(to: point(edge.x2,edge.y2))
            }
            NSColor.white.withAlphaComponent(0.9).setStroke(); outline.stroke()
        }
        if isPreview && !workingEdges.isEmpty {
            NSGraphicsContext.saveGraphicsState()
            let yellow=NSColor(calibratedRed: 1,green: 0.88,blue: 0.38,alpha: 0.55+0.35*pulse)
            let shadow=NSShadow(); shadow.shadowColor=yellow; shadow.shadowBlurRadius=4; shadow.set()
            yellow.setStroke()
            let outline=NSBezierPath(); outline.lineWidth=2; outline.lineCapStyle = .round
            for edge in workingEdges {
                func point(_ x: Int,_ y: Int) -> NSPoint { NSPoint(x: min(bounds.width-1,max(1,CGFloat(x)*w)),y: min(bounds.height-1,max(1,CGFloat(y)*h))) }
                outline.move(to: point(edge.x1,edge.y1)); outline.line(to: point(edge.x2,edge.y2))
            }
            outline.stroke(); NSGraphicsContext.restoreGraphicsState()
        }
    }
    private func handIndex(at point: NSPoint, clamp: Bool = false) -> Int? {
        guard let geometry = HandGridGeometry(width: Double(bounds.width), height: Double(bounds.height)) else { return nil }
        let x = clamp ? min(max(0,point.x),bounds.width - 0.001) : point.x
        let y = clamp ? min(max(0,point.y),bounds.height - 0.001) : point.y
        return geometry.handIndex(x: Double(x), y: Double(y))
    }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        guard !isPreview else { return }
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let index = handIndex(at: point) else { return }
        if !allowsGroupSelection {
            selected = hands[index]; selectedHands = [selected]; onSelect?(selected); onCycle?(selected); return
        }
        let base = selectedHands, additive = event.modifierFlags.contains(.shift)
        let deselectOnly = !additive && base.count > 1 && !base.contains(hands[index])
        gesture = Gesture(start: point, index: index, base: base, additive: additive, deselectOnly: deselectOnly)
        selected = hands[index]
        if deselectOnly { selectedHands = [] }
        else if additive { selectedHands.insert(selected) }
        else if !selectedHands.contains(selected) { selectedHands = [selected] }
        onSelect?(selected)
    }
    override func mouseDragged(with event: NSEvent) {
        guard !isPreview, allowsGroupSelection, var gesture = gesture else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let index = handIndex(at: point, clamp: true) else { return }
        if hypot(point.x - gesture.start.x, point.y - gesture.start.y) >= 4 || index != gesture.index { gesture.dragged = true }
        guard gesture.dragged else { return }
        self.gesture = gesture
        let rectangle = rectangularHands(from: gesture.index, through: index)
        selectedHands = gesture.additive ? gesture.base.union(rectangle) : rectangle
        selected = hands[index]; onSelect?(selected)
    }
    override func mouseUp(with event: NSEvent) {
        guard let pending = gesture, !isPreview, allowsGroupSelection else { gesture = nil; return }
        mouseDragged(with: event)
        let dragged = gesture?.dragged ?? pending.dragged
        gesture = nil
        if !dragged && !pending.additive && !pending.deselectOnly { onCycle?(hands[pending.index]) }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard !isPreview else { return }
        gesture = nil; window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let index = handIndex(at: point) else { return }
        if allowsGroupSelection && !event.modifierFlags.contains(.shift) && selectedHands.count > 1 && !selectedHands.contains(hands[index]) {
            selected = hands[index]; clearHandSelection(); return
        }
        selected = hands[index]
        if allowsGroupSelection && event.modifierFlags.contains(.shift) { selectedHands.insert(selected) }
        else if !allowsGroupSelection || !selectedHands.contains(selected) { selectedHands = [selected] }
        onSelect?(selected); onEdit?(selected)
    }
}
// Written for Sui by us: a scrolling sidebar starts at Actions at the top.
final class SidebarStack: NSStackView {
    override var isFlipped: Bool { true }
}
struct PreflopEditState: Equatable {
    let profiles: [String:PreflopRangeProfile]
    let selection: Set<String>
    let focus: String
}

final class Desktop: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var root: URL
    let initial: Spot?
    let remainder: String
    let raiseBB: String?
    var preflop: Preflop?
    var postflop: Postflop?
    let streetSolves = StreetSolveHistory()
    let solveCache: SolveCache
    let studyStore: HandStudyStore
    var activeStudy: HandStudy?
    // Exploring another setup must not write its actions or ranges into the
    // last solve. Keep references to the original decision until a street
    // is revisited or a replacement result has been accepted.
    private struct RetainedSolve {
        let pre: Preflop?
        var post: Postflop?
        let players: Int
        let stakes: String
        let drafts: [String: StartingRangePresetDraft]
    }
    private var retainedSolve: RetainedSolve?
    private var solvedDecision: Postflop? { retainedSolve?.post ?? postflop }
    private func retainSolve() {
        guard retainedSolve == nil, postflop != nil || !streetSolves.entries.isEmpty else { return }
        retainedSolve = RetainedSolve(pre: preflop, post: postflop,
            players: activeStudy?.players ?? preflop?.players ?? tableSize.selectedItem?.tag ?? 6,
            stakes: activeStudy?.stakes ?? preflop?.stakes ?? stakesPicker.titleOfSelectedItem ?? "NL50",
            drafts: startingRangeDrafts)
    }
    private func returnToSolve(_ post: Postflop) {
        if let saved = retainedSolve {
            preflop = saved.pre
            tableSize.selectItem(withTag: saved.players)
            stakesPicker.selectItem(withTitle: saved.stakes)
            startingRangeDrafts = saved.drafts
            retainedSolve = nil
        }
        postflop = post; pendingHandoff = nil; setup.isHidden = true; flopSetup.isHidden = true
        mode.selectItem(at: 1)
        restoreSolveSettings(post.input); renderPostflop()
    }
    // Automatic recovery records do not replace the user's naming decision.
    private var solveChanged = false
    var needsSolveSave: Bool {
        if solveChanged { return true }
        guard let post = solvedDecision else { return false }
        guard let active = activeStudy, !active.streets.isEmpty else { return true }
        let id = UUID(uuidString: URL(fileURLWithPath: post.resultPath).lastPathComponent)
        return id != active.currentSolveID || post.actionHistory != active.history
    }
    var chooseSolveExit: (String) -> DraftExitChoice = DraftExitChoice.ask
    private var resolvingSolveExit = false
    private var saveAfterStop: ((Bool) -> Void)?
    private weak var solveNameEditor: RangeNameEditor?
    private var closingAfterApproval = false
    let saveStudyButton = NSButton(title: "Save solve", target: nil, action: nil)
    let saveRangeButton = NSButton(title: "Save range", target: nil, action: nil)
    let gameButton = NSButton()
    let rangeButton = NSButton(title: "Range", target: nil, action: nil)
    private let gamePopover = NSPopover()
    let rakePicker = NSSegmentedControl(labels: ["NL50", "NL500", "Unraked"], trackingMode: .selectOne, target: nil, action: nil)
    let savedSolvesButton=NSButton(title: "Load solve",target: nil,action: nil)
    let streetNavigation = NSStackView()
    var pendingHandoff: PostflopHandoff?
    private var startingRangeDrafts: [String: StartingRangePresetDraft] = [:]
    let flopSetup = NSStackView()
    var selectedFlop = [String]()
    private var preparedLockRequest: PostflopInput?
    var solverControl = SolverControl()
    var resettingSolve = false
    var busy = false
    let inspector = NSView()
    let sidebarScroll = NSScrollView()
    var inspectorSections = [NSStackView]()
    let grid = Grid()
    var progressTimer: Timer?
    let mode = NSPopUpButton()
    // Written for Sui by us: table/rake changes and Reset start a fresh hand.
    let tableSize = NSPopUpButton()
    let stakesPicker = NSPopUpButton()
    let stopNowButton = NSButton(title: "Stop now", target: nil, action: nil)
    let resetButton = NSButton(title: "Use range", target: nil, action: nil)
    let discardRangeButton=NSButton(title: "Discard changes",target: nil,action: nil)
    var rangeStore: PreflopRangeStore?
    var rangeStoreError: Error?

    let historyPanel = NSStackView()
    let historyScroll = ActionHistoryScrollView()
    var historyStrip: ActionHistoryStrip { historyScroll.strip }
    let status = NSTextField(labelWithString: "")
    let seats = NSStackView()
    let seatTile = SeatTile()
    let opponentSeatTile = SeatTile()
    let potAmount = NSTextField(labelWithString: "")
    let solveActivity=NSStackView()
    let solveSpinner=NSProgressIndicator()
    let elapsedSolve=NSTextField(labelWithString: "0:00")
    // Written for Sui by us: show board cards using the selector's card tiles.
    let boardCards = NSStackView()
    let detail = NSTextField(wrappingLabelWithString: "")
    let selectedMix = FrequencyView()
    let lockHandButton = NSButton(), unlockHandButton = NSButton()
    let lockControls = NSStackView()
    let comboDetails = NSStackView()
    var suitCombosExpanded = false
    let rangeMix = FrequencyView()
    let source = NSTextField(wrappingLabelWithString: "")
    let legend = NSStackView()
    let setup = NSStackView()
    let betSizePicker = NSStackView()
    var betSizeButtons = [NSButton]()
    let storageBudget = NSTextField(string: "")
    let lowMemoryButton = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private(set) var lowMemoryEnabled: Bool {
        didSet { lowMemoryButton.state = lowMemoryEnabled ? .on : .off }
    }
    let raiseLimitPicker = NSPopUpButton()
    let threadPicker = NSPopUpButton()
    var selectedBoard = [String]()
    let boardButton = NSButton(title: "Choose board…", target: nil, action: nil)
    let pot = NSTextField(string: "6")
    let stack = NSTextField(string: "97.5")
    let ip = NSTextField(string: "")
    let oop = NSTextField(string: "")
    var chooseDraftExit: (String) -> DraftExitChoice = DraftExitChoice.ask
    private var resolvingRangeExit = false
    lazy var commands = SuiCommands(editingRange: { [weak self] in self?.preflop?.isEditingRange == true }, modalActive: { [weak self] in self?.hasCommandModal == true }, enabled: { [weak self] id in self?.commandEnabled(id) ?? false }, perform: { [weak self] id in self?.performCommand(id) })
    let rangeEditHistory = RangeEditHistory<PreflopEditState>()
    var actionKeys = [String]()
    init(root: URL, spots: [Spot], initial: Spot?, remainder: String, raiseBB: String?, postflop: Postflop? = nil, solveCache: SolveCache = SolveCache(), studyStore: HandStudyStore = HandStudyStore()) {
        self.solveCache = solveCache; self.studyStore = studyStore
        lowMemoryEnabled = postflop?.input.lowMemory ?? usesCompactRiver(launchSolverOptions)
        self.root = root; self.initial = initial; self.remainder = remainder; self.raiseBB = raiseBB; self.postflop = postflop
    }
    func label(_ text: String, size: CGFloat = 13, bold: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular); return field
    }
    func row(_ views: [NSView]) -> NSStackView { let row = NSStackView(views: views); row.spacing = 10; return row }
    func configureSolverSettings() {
        // Written for Sui by us: choose any number of sizes before the next solve.
        betSizePicker.orientation = .vertical; betSizePicker.alignment = .leading; betSizePicker.spacing = 12
        betSizePicker.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        SuiStyle.surface(betSizePicker)
        let sizesRow = row([label("Bet sizes · pot", size: 12, bold: true)])
        let limitsRow = NSStackView(); limitsRow.spacing = 10
        betSizePicker.addArrangedSubview(sizesRow)
        betSizePicker.addArrangedSubview(limitsRow)
        for (index, size) in PostflopBetSize.allCases.enumerated() {
            let button = NSButton(checkboxWithTitle: size.title, target: nil, action: nil)
            button.tag = index
            button.state = (postflop?.betSizes ?? defaultPostflopBetSizes).contains(size) ? .on : .off
            button.toolTip = "Applies to bets, raises and donks on every street of the next solve. Sizes cap at the remaining stack."
            betSizeButtons.append(button); sizesRow.addArrangedSubview(button)
        }
        let savedBudget = UserDefaults.standard.double(forKey: "solverStorageBudgetGiB")
        let initialBudget = postflop?.storageBudgetGiB ?? (savedBudget.isFinite && savedBudget > 0 ? savedBudget : defaultSolverStorageBudgetGiB)
        storageBudget.stringValue = String(format: "%.4g", initialBudget)
        storageBudget.widthAnchor.constraint(equalToConstant: 60).isActive = true
        storageBudget.toolTip = "Estimated RAM for solver strategy arrays, not disk space. Total RAM use can be higher."
        limitsRow.addArrangedSubview(label("RAM budget (GiB)", size: 12))
        limitsRow.addArrangedSubview(storageBudget)
        commands.bindToggle(lowMemoryButton, to: .lowMemory) { [weak self] in self?.lowMemoryEnabled == true }
        lowMemoryButton.toolTip = "Compress future river averages to save RAM. EVs and convergence can change slightly. The selected river uses full precision."
        limitsRow.addArrangedSubview(lowMemoryButton)
        raiseLimitPicker.addItems(withTitles: ["0", "1", "2"])
        let savedRaises = UserDefaults.standard.object(forKey: "solverRaiseLimit") as? Int ?? 2
        let initialRaises = postflop?.raiseLimit ?? savedRaises
        raiseLimitPicker.selectItem(at: (0...2).contains(initialRaises) ? initialRaises : 2)
        raiseLimitPicker.toolTip = "Maximum raises per street after the opening bet. At 2: bet → raise → reraise, then call or fold. Applies to every modeled street."
        limitsRow.addArrangedSubview(label("Re-raises / street", size: 12))
        limitsRow.addArrangedSubview(raiseLimitPicker)
        threadPicker.addItems(withTitles: (1...solverThreadLimit).map(String.init))
        threadPicker.selectItem(at: solverThreads - 1)
        threadPicker.target = self; threadPicker.action = #selector(changeSolverThreads)
        threadPicker.toolTip = "Processor cores used by the next solve. More are faster but leave less for other apps. Results stay the same."
        limitsRow.addArrangedSubview(label("Threads", size: 12))
        limitsRow.addArrangedSubview(threadPicker)
        // The stack only insets its leading edge when rows hug their content.
        for row in [sizesRow, limitsRow] {
            row.trailingAnchor.constraint(lessThanOrEqualTo: betSizePicker.trailingAnchor, constant: -betSizePicker.edgeInsets.right).isActive = true
        }
    }
    @objc func changeSolverThreads() {
        UserDefaults.standard.set(threadPicker.indexOfSelectedItem + 1, forKey: solverThreadsKey)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let menu = NSMenu(), appItem = NSMenuItem(), appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Sui", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; menu.addItem(appItem)
        let editItem=NSMenuItem(), editMenu=NSMenu(title: "Edit")
        for (title,selector,key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            editMenu.addItem(withTitle: title,action: Selector(selector),keyEquivalent: key)
        }
        let commandMenus = commands.menus()
        for (index,item) in commands.editMenuItems().enumerated() { editMenu.insertItem(item, at: index) }
        editMenu.insertItem(.separator(), at: 2)
        menu.addItem(commandMenus[0])
        editItem.submenu=editMenu; menu.addItem(editItem)
        for item in commandMenus.dropFirst() { menu.addItem(item) }
        NSApp.mainMenu=menu
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 900), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.delegate = self
        window.title = "Sui"; window.titleVisibility = .hidden; window.minSize = NSSize(width: 1100, height: 850)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = SuiStyle.background
        window.titlebarSeparatorStyle = .none
        let content = window.contentView!
        mode.addItems(withTitles: ["Preflop", "Postflop"]); mode.target = self; mode.action = #selector(changeMode)
        for count in stride(from: 9, through: 2, by: -1) {
            tableSize.addItem(withTitle: count == 2 ? "Heads-up (2)" : "\(count) players")
            tableSize.lastItem?.tag = count
        }
        tableSize.selectItem(withTag: 6); tableSize.target = self; tableSize.action = #selector(changeTableSize)
        stakesPicker.addItems(withTitles: ["NL50", "NL500", "Unraked"])
        stakesPicker.target = self; stakesPicker.action = #selector(changeTableSize)
        stakesPicker.autoenablesItems = false
        do { rangeStore=try PreflopRangeStore() } catch { rangeStoreError=error }
        commands.bind(resetButton, to: .rangeUse)
        commands.bind(discardRangeButton, to: .rangeDiscard)
        discardRangeButton.isHidden=true
        configureHistory()
        commands.bind(stopNowButton, to: .solverStop)
        stopNowButton.isHidden = true
        status.maximumNumberOfLines = 2
        setup.orientation = .vertical; setup.alignment = .leading; setup.spacing = 12
        setup.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        SuiStyle.surface(setup)
        commands.bind(boardButton, to: .chooseBoard)
        setup.addArrangedSubview(row([label("Board"), boardButton, label("Pot (BB)"), pot, label("Effective stack (BB)"), stack]))
        let oopLabel = label("OOP range", size: 12); oopLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true
        let ipLabel = label("IP range", size: 12); ipLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true
        setup.addArrangedSubview(row([oopLabel, oop, NSButton(title: "File…", target: self, action: #selector(chooseOOP))]))
        setup.addArrangedSubview(row([ipLabel, ip, NSButton(title: "File…", target: self, action: #selector(chooseIP))]))
        let solveButton = NSButton(); commands.bind(solveButton, to: .solverStart)
        solveButton.bezelStyle = .rounded; solveButton.bezelColor = SuiStyle.accent
        let setupLocks = NSButton(); commands.bind(setupLocks, to: .prepareLocks)
        setup.addArrangedSubview(row([solveButton, setupLocks]))
        flopSetup.spacing = 10; flopSetup.alignment = .centerY
        let chooseFlopButton = NSButton(); commands.bind(chooseFlopButton, to: .chooseFlop)
        flopSetup.addArrangedSubview(chooseFlopButton)
        let flopLocks = NSButton(); commands.bind(flopLocks, to: .prepareLocks)
        flopSetup.addArrangedSubview(flopLocks)
        flopSetup.isHidden = true
        status.font = .systemFont(ofSize: 18, weight: .medium)
        // Written for Sui by us: keep card tiles beside the pot and acting seat.
        boardCards.orientation = .horizontal; boardCards.spacing = 3; boardCards.isHidden = true
        solveSpinner.style = .spinning; solveSpinner.controlSize = .small
        solveSpinner.isDisplayedWhenStopped=false
        solveSpinner.widthAnchor.constraint(equalToConstant: 16).isActive=true
        solveSpinner.heightAnchor.constraint(equalToConstant: 16).isActive=true
        elapsedSolve.font = .monospacedDigitSystemFont(ofSize: 12,weight: .regular)
        elapsedSolve.textColor = .secondaryLabelColor
        elapsedSolve.setAccessibilityLabel("Elapsed solve time")
        solveActivity.addArrangedSubview(solveSpinner); solveActivity.addArrangedSubview(elapsedSolve)
        solveActivity.spacing=7; solveActivity.isHidden=true
        commands.bind(savedSolvesButton, to: .solveLoad)
        potAmount.font = SeatTile.font
        seats.addArrangedSubview(seatTile)
        seats.addArrangedSubview(opponentSeatTile)
        seats.spacing = 4; seats.alignment = .centerY
        for tile in [seatTile, opponentSeatTile] {
            tile.widthAnchor.constraint(equalToConstant: SeatTile.size.width).isActive = true
            tile.heightAnchor.constraint(equalToConstant: SeatTile.size.height).isActive = true
        }
        let statusRow = row([boardCards, seats, potAmount, status, solveActivity])
        statusRow.alignment = .centerY
        showHandStatus()
        configureSolverSettings()
        rakePicker.selectedSegment = 0; rakePicker.target = self; rakePicker.action = #selector(changeRake)
        rakePicker.toolTip = "NL50/NL500 select imported chart presets. Unraked uses manual ranges."
        configureGamePopover()
        commands.bind(gameButton, to: .gameOptions)
        rangeButton.target = self; rangeButton.action = #selector(showRangeMenu)
        commands.bind(saveRangeButton, to: .rangeSave)
        commands.bind(saveStudyButton, to: .solveSave)
        let spacer = NSView()
        let masthead = row([gameButton, rangeButton, resetButton, saveRangeButton, discardRangeButton,
                            stopNowButton, spacer, saveStudyButton, savedSolvesButton])
        masthead.alignment = .centerY
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let header = NSStackView(views: [masthead, historyPanel, setup, betSizePicker, statusRow, flopSetup]); header.orientation = .vertical; header.alignment = .leading; header.spacing = 16
        masthead.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        historyPanel.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        legend.orientation = .vertical; legend.alignment = .leading; legend.spacing = 6
        detail.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        source.font = .systemFont(ofSize: 11); source.textColor = .secondaryLabelColor
        selectedMix.isHidden = true; rangeMix.isHidden = true
        comboDetails.orientation = .vertical; comboDetails.alignment = .leading; comboDetails.spacing = 8
        comboDetails.widthAnchor.constraint(equalToConstant: 260).isActive = true
        comboDetails.isHidden = true
        func section(_ title: String, views: [NSView]) -> NSStackView {
            let heading = SuiStyle.caption(title)
            let stack = NSStackView(views: [heading] + views)
            stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12
            stack.widthAnchor.constraint(equalToConstant: 260).isActive = true
            for view in views { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
            return stack
        }
        lockControls.addArrangedSubview(lockHandButton)
        lockControls.addArrangedSubview(unlockHandButton)
        lockControls.isHidden = true
        inspectorSections = [section("ACTIONS", views: [legend]), section("RANGE", views: [rangeMix]), section("SELECTED HAND", views: [selectedMix, lockControls, comboDetails])]
        let sidebar = SidebarStack(views: inspectorSections + [detail, source])
        sidebar.orientation = .vertical; sidebar.alignment = .leading; sidebar.spacing = 28
        sidebar.edgeInsets = NSEdgeInsets(top: 22, left: 20, bottom: 22, right: 20)
        sidebarScroll.drawsBackground = false; sidebarScroll.hasVerticalScroller = true
        sidebarScroll.autohidesScrollers = true; sidebarScroll.scrollerStyle = .overlay
        sidebarScroll.documentView = sidebar
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.widthAnchor.constraint(equalTo: sidebarScroll.contentView.widthAnchor).isActive = true
        sidebarScroll.translatesAutoresizingMaskIntoConstraints = false; inspector.addSubview(sidebarScroll)
        NSLayoutConstraint.activate([
            sidebarScroll.topAnchor.constraint(equalTo: inspector.topAnchor), sidebarScroll.bottomAnchor.constraint(equalTo: inspector.bottomAnchor),
            sidebarScroll.leadingAnchor.constraint(equalTo: inspector.leadingAnchor), sidebarScroll.trailingAnchor.constraint(equalTo: inspector.trailingAnchor)
        ])
        let divider = NSBox(); divider.boxType = .separator
        for v in [header, divider, grid, inspector] { v.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 16), header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28), header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            divider.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 20), divider.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28), divider.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            grid.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 22), grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28), grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            inspector.topAnchor.constraint(equalTo: grid.topAnchor), inspector.leadingAnchor.constraint(equalTo: grid.trailingAnchor, constant: 24), inspector.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28), inspector.widthAnchor.constraint(equalToConstant: 300), inspector.bottomAnchor.constraint(equalTo: grid.bottomAnchor)
        ])
        grid.onSelect = { [weak self] _ in self?.updateDetail() }
        grid.onCycle = { [weak self] hand in
            guard let self=self, !self.busy, self.postflop==nil, let pre=self.preflop, pre.isEditingRange, !pre.finished else { return }
            do { try self.performRangeEdit { try pre.cycleHands(self.grid.selectedHands, reference: hand) } } catch { self.setSource(String(describing: error)) }
        }
        grid.onEdit = { [weak self] hand in self?.editRangeHand(hand) }
        selectedMix.onSuitToggle = { [weak self] in
            guard let self = self else { return }
            self.commands.execute(.toggleSuits)
        }
        if let postflop = postflop {
            let output = URL(fileURLWithPath: postflop.resultPath)
            if let data = try? Data(contentsOf: output.appendingPathComponent("setup.json")),
               let input = try? JSONDecoder().decode(PostflopInput.self, from: data) {
                streetSolves.remember(input, output: output, owned: false)
            }
            mode.selectItem(at: 1); setup.isHidden = true; renderPostflop()
        }
        else if let initial = initial {
            betSizePicker.isHidden = true
            setup.isHidden = true
            showHistory([])
            stakesPicker.selectItem(at: 1); rakePicker.selectedSegment = 1
            do {
                show(try chart(initial, remainder: remainder, raiseBB: raiseBB), clickable: false)
                showHandStatus(seat: initial.position, message: "Chart preview")
            }
            catch { showError(error) }
        } else { changeMode() }
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    private func configureGamePopover() {
        let controller = NSViewController()
        let controls = row([rakePicker, tableSize, mode])
        controls.alignment = .centerY
        controls.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        controller.view = controls
        gamePopover.contentViewController = controller
        gamePopover.contentSize = controls.fittingSize
        gamePopover.behavior = .transient
    }
    private func showGameOptions() {
        if gamePopover.isShown { gamePopover.close() }
        else { gamePopover.show(relativeTo: gameButton.bounds, of: gameButton, preferredEdge: .minY) }
    }
    var rangeMenuCommands: [SuiCommandID] {
        guard preflop?.isEditingRange != true else { return [] }
        return [.rangeLoad, .rangeEdit] + (commandEnabled(.rangeSave) ? [.rangeSave] : [])
    }
    @objc private func showRangeMenu() {
        guard !rangeButton.isHidden, rangeButton.isEnabled, !hasCommandModal, !resolvingRangeExit else { return }
        commands.popup(rangeMenuCommands, from: rangeButton)
    }
    private static let streetCommands: [(count: Int, id: SuiCommandID)] = [
        (0, .historyPreflop), (3, .historyFlop), (4, .historyTurn), (5, .historyRiver)
    ]
    private lazy var streetButtons: [NSButton] = Self.streetCommands.map { street in
        let button = NSButton()
        commands.bind(button, to: street.id)
        button.tag = street.count
        return button
    }
    func configureHistory() {
        historyScroll.heightAnchor.constraint(equalToConstant: ActionHistoryStrip.height).isActive = true
        historyPanel.orientation = .vertical; historyPanel.alignment = .leading; historyPanel.spacing = 4
        historyPanel.edgeInsets = NSEdgeInsets(top: 7, left: 10, bottom: 7, right: 10)
        historyPanel.wantsLayer = true; historyPanel.layer?.cornerRadius = 8
        historyPanel.layer?.backgroundColor = SuiStyle.panel.cgColor
        historyPanel.layer?.borderWidth = 1; historyPanel.layer?.borderColor = SuiStyle.rule.cgColor
        historyPanel.addArrangedSubview(streetNavigation)
        historyPanel.addArrangedSubview(historyScroll)
        historyStrip.onAction = { [weak self] index in self?.rewindAction(index) }
        historyStrip.onStreet = { [weak self] name in
            if let id = Self.streetCommands.first(where: { SuiCommands.definition($0.id).title == name })?.id {
                self?.commands.execute(id)
            }
        }
        historyScroll.widthAnchor.constraint(equalTo: historyPanel.widthAnchor, constant: -20).isActive = true
        historyPanel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for button in streetButtons { streetNavigation.addArrangedSubview(button) }
    }
    func showHistory(_ actions: [HandHistoryAction]) {
        refreshRangePicker()
        for button in streetButtons {
            button.isHidden = button.tag != 0 && streetSolves.entries[button.tag] == nil
            SuiCommands.refreshButtons(in: button)
        }
        historyScroll.show(actions)
        window.contentView?.layoutSubtreeIfNeeded()
    }
    // Written for Sui by us: reuse the exact tile size, suit colors and drawing from the picker.
    func showBoard(_ cards: [String]) {
        for view in boardCards.arrangedSubviews { boardCards.removeArrangedSubview(view); view.removeFromSuperview() }
        for card in cards {
            let tile = CardButton()
            tile.title = cardDisplay(card); tile.displayOnly = true; tile.isBordered = false
            tile.widthAnchor.constraint(equalToConstant: 40).isActive = true
            tile.heightAnchor.constraint(equalToConstant: 42).isActive = true
            boardCards.addArrangedSubview(tile)
        }
        boardCards.isHidden = cards.isEmpty
    }
    private func bbText(_ amount: Double) -> String {
        amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) + " BB"
    }

    func showHandStatus(seat: String? = nil, opponent: String? = nil, pot: Double? = nil, message: String = "") {
        seatTile.show(seat, acting: opponent == nil && pot != nil)
        opponentSeatTile.show(opponent)
        seats.isHidden = seatTile.isHidden && opponentSeatTile.isHidden
        potAmount.stringValue = pot.map(bbText) ?? ""
        potAmount.isHidden = pot == nil
        potAmount.setAccessibilityLabel(pot == nil ? "" : "Pot " + potAmount.stringValue)
        status.stringValue = message
        status.isHidden = message.isEmpty
    }

    private func showHandoffStatus(_ handoff: PostflopHandoff) {
        showHandStatus(seat: handoff.oopSeat, opponent: handoff.ipSeat, pot: handoff.pot,
                       message: "Stack " + bbText(handoff.stack))
    }

    func clear() {
        inspector.layer?.backgroundColor = NSColor.clear.cgColor
        inspector.layer?.borderWidth = 0
        inspectorSections.forEach { $0.isHidden = true }
        grid.chart = nil; detail.stringValue = ""; setSource(""); actionKeys = []
        selectedMix.isHidden = true; rangeMix.isHidden = true; comboDetails.isHidden = true
        for view in legend.arrangedSubviews { legend.removeArrangedSubview(view); view.removeFromSuperview() }
    }
    func show(_ chart: Chart, clickable: Bool = true) {
        clear(); grid.chart = chart
        SuiStyle.surface(inspector)
        inspectorSections.forEach { $0.isHidden = false }
        let breakdown = chart.actionBreakdown
        rangeMix.show(actions: chart.actions, frequencies: breakdown)
        for (index, action) in chart.actions.enumerated() {
            let button = StrategyActionButton(title: action, target: self, action: #selector(selectAction(_:)))
            button.tag = index; button.isEnabled = clickable && preflop?.isEditingRange != true; button.bezelStyle = .rounded
            legend.addArrangedSubview(button)
            button.widthAnchor.constraint(equalTo: legend.widthAnchor).isActive = true
            button.heightAnchor.constraint(equalToConstant: 38).isActive = true
        }
        setSource("")
        source.toolTip = chart.source + "\n\n" + chart.note
        updateDetail()
    }
    func setSource(_ text: String) {
        source.stringValue = text
        source.isHidden = text.isEmpty
    }
    func showError(_ error: Error) { clear(); setSource(String(describing: error)) }
    private func requestCancelRun() {
        guard busy, !resolvingSolveExit, !resettingSolve else { return }
        if grid.isPreview, grid.chart?.actions.isEmpty == false {
            resolveSolveExit { [weak self] allowed in
                if allowed, self?.busy == true { self?.cancelRun() }
            }
        } else { cancelRun() }
    }
    @objc func changeTableSize() {
        gamePopover.close()
        guard !busy else { return }
        let requested = tableSize.selectedItem?.tag
        if let current = preflop?.players ?? activeStudy?.players { tableSize.selectItem(withTag: current) }
        resolveRangeEdits { [weak self] allowed in
            guard let self, allowed else { return }
            self.retainSolve()
            if let requested { self.tableSize.selectItem(withTag: requested) }
            self.startNewHand()
        }
    }
    private func cancelRun() {
        resettingSolve = true
        resetButton.title = "Cancelling…"
        resetButton.isEnabled = false
        stopNowButton.isEnabled = false
        status.stringValue = "Stopping solver…"
        solverControl.cancel()
    }
    private func startNewHand() {
        mode.selectItem(at: 0)
        selectedFlop = []; selectedBoard = []; boardButton.title = "Choose board…"
        applyMode()
    }
    @objc func changeMode() {
        gamePopover.close()
        guard !busy else { return }
        let requested = mode.indexOfSelectedItem
        if preflop?.isEditingRange == true {
            mode.selectItem(at: postflop != nil || pendingHandoff != nil || !setup.isHidden && preflop == nil ? 1 : 0)
        }
        resolveRangeEdits { [weak self] allowed in
            guard let self, allowed else { return }
            self.mode.selectItem(at: requested)
            self.applyMode()
        }
    }
    private func applyMode() {
        retainSolve()
        if retainedSolve == nil { activeStudy = nil; solveChanged = false }
        defer { if let content = window?.contentView { SuiCommands.refreshButtons(in: content) } }
        rangeEditHistory.removeAll(); startingRangeDrafts.removeAll(); preparedLockRequest = nil
        let profiles=preflop?.rangeProfiles ?? [:]
        suitCombosExpanded = false
        // Written for Sui by us: clear the previous board when starting a new flow.
        showBoard([])
        postflop = nil; preflop = nil; pendingHandoff = nil; flopSetup.isHidden = true; clear()
        betSizePicker.isHidden = mode.indexOfSelectedItem == 0
        setup.isHidden = mode.indexOfSelectedItem == 0
        showHistory([])
        if mode.indexOfSelectedItem == 0 {
            let players = tableSize.selectedItem?.tag ?? 6
            stakesPicker.item(at: 1)?.isEnabled = players == 6
            stakesPicker.item(at: 1)?.toolTip = "The existing NL500 pack covers 6 players only."
            if players != 6 && stakesPicker.indexOfSelectedItem == 1 { stakesPicker.selectItem(at: 0) }
            let stakes = stakesPicker.titleOfSelectedItem ?? "NL50"
            do {
                preflop = try preflopLibrary(players, stakes: stakes)
                preflop?.rangeProfiles=profiles.filter { $0.value.scope.players==players && $0.value.scope.stakes==stakes }
                renderPreflop()
            }
            catch { showHandStatus(message: "Preflop"); showError(error) }
        } else { showHandStatus(message: "Postflop · Heads-up · No rake") }
    }
    func renderPreflop() {
        defer { if let content = window?.contentView { SuiCommands.refreshButtons(in: content) } }
        guard let preflop = preflop else { return }
        showHistory(preflop.actionHistory)
        if let ending = preflop.ending { showHandStatus(message: ending) }
        else { showHandStatus(seat: preflop.finished ? nil : preflop.actor, pot: preflop.pot) }
        do {
            if let current = try preflop.currentChart() { show(current); actionKeys = current.actions }
            else {
                clear()
                if preflop.ending != nil { pendingHandoff = nil; flopSetup.isHidden = true; return }
                let handoff = try preflop.handoff()
                pendingHandoff = handoff
                mode.selectItem(at: 1); betSizePicker.isHidden = false; setup.isHidden = true; flopSetup.isHidden = false
                selectedFlop = []
                showHandoffStatus(handoff)
                flopSetup.toolTip = "No rake"
                refreshRangePicker()
            }
        } catch { showError(error) }
    }
    func renderPostflop() {
        defer { if let content = window?.contentView { SuiCommands.refreshButtons(in: content) } }
        guard let postflop = postflop else { return }
        // Written for Sui by us: board ranks/suits are rendered as tiles, not plain text.
        showHistory(postflop.actionHistory)
        betSizePicker.isHidden = !postflop.needsCard
        showBoard(postflop.board)
        let actor = postflop.node.decision != nil ? postflop.actor : nil
        showHandStatus(seat: actor, pot: postflop.pot, message: postflop.input.isLocked ? "Node locked" : "")
        do {
            if let ending = postflop.ending { clear(); showHandStatus(message: ending); return }
            if postflop.needsCard {
                guard !postflop.nextCards.isEmpty else {
                    betSizePicker.isHidden = true
                    clear(); showHandStatus(pot: postflop.pot, message: "No hands reach this line")
                    return
                }
                clear()
                let nextCard = NSButton(); commands.bind(nextCard, to: .chooseNextCard, title: postflop.board.count == 3 ? "Choose turn…" : "Choose river…")
                legend.addArrangedSubview(nextCard)
                inspectorSections[0].isHidden = false
            } else if let current = try postflop.currentChart() { show(current); actionKeys = postflop.actions; setSource(postflop.convergence); source.toolTip = current.source + "\n" + current.note + "\n" + postflop.resultPath }
        } catch { showError(error) }
    }
    @objc func selectAction(_ sender: NSButton) {
        guard !busy, actionKeys.indices.contains(sender.tag) else { return }
        do {
            if let postflop = postflop { try postflop.advance(actionKeys[sender.tag]); renderPostflop() }
            else if let preflop = preflop { try preflop.advance(actionKeys[sender.tag]); renderPreflop() }
            try persistStudy()
        } catch { showError(error) }
    }
    func flopPicker(handoff: PostflopHandoff?) -> CardPicker {
        let ipRange = handoff?.ipRange ?? (try? PostflopInput.readRange(ip.stringValue))
        let oopRange = handoff?.oopRange ?? (try? PostflopInput.readRange(oop.stringValue))
        let ipCombos = ipRange.flatMap { try? expandRange($0, board: []) }
        let oopCombos = oopRange.flatMap { try? expandRange($0, board: []) }
        return CardPicker(title: handoff == nil ? "Choose board" : "Choose flop",
                                selected: handoff == nil ? selectedBoard : selectedFlop,
                                used: [], minimum: 3, maximum: handoff == nil ? 5 : 3) { board in
            // Standalone setup also supports picking a board before entering ranges.
            guard let ipCombos, let oopCombos else { return true }
            let blocked = Set(board)
            return hasCompatibleHands(ipCombos.filter { blocked.isDisjoint(with: comboCards($0.key)) },
                                      oopCombos.filter { blocked.isDisjoint(with: comboCards($0.key)) })
        }
    }
    func chooseBoard() {
        guard !busy else { return }
        flopPicker(handoff: nil).present(on: window) { [weak self] cards in
            self?.selectedBoard = cards
            self?.boardButton.title = cards.map(cardDisplay).joined(separator: " ")
        }
    }
    func chooseFlop() {
        guard !busy, let handoff = pendingHandoff else { return }
        flopPicker(handoff: handoff).present(on: window) { [weak self] cards in
            self?.selectedFlop = cards; self?.continueToFlop()
        }
    }
    @objc func dealCard() {
        guard !busy, let postflop = postflop, postflop.needsCard else { return }
        CardPicker(title: postflop.board.count == 3 ? "Choose turn" : "Choose river", selected: [], used: postflop.board,
                   allowed: Set(postflop.nextCards), minimum: 1, maximum: 1).present(on: window) { [weak self] cards in
            guard let self = self, !self.busy, let card = cards.first else { return }
            do { try self.beginSolve(postflop.nextStreetInput(card), nextStreet: true) }
            catch {
                self.renderPostflop()
                self.setSource(String(describing: error))
            }
        }
    }
    func updateDetail() {
        guard let current = grid.chart, let values = current.frequencies[grid.selected] else { return }
        let locked = postflop?.lock(for: grid.selected) != nil
        commands.bind(lockHandButton, to: .lockHand, title: locked ? "Edit lock…" : "Lock hand…")
        commands.bind(unlockHandButton, to: .unlockHand, title: "Unlock")
        unlockHandButton.isHidden = !locked
        lockControls.isHidden = postflop == nil || (!locked && !lockHandButton.isEnabled)
        selectedMix.suitsExpanded = suitCombosExpanded
        selectedMix.show(actions: current.actions, frequencies: values, hand: grid.selected)
        comboDetails.isHidden = !suitCombosExpanded
        if suitCombosExpanded { showSuitCombinations(current, hand: grid.selected) }
        detail.isHidden = values.reduce(0, +) > 0
        detail.stringValue = detail.isHidden ? "" : "Outside current range"
    }
    func showSuitCombinations(_ chart: Chart, hand: String) {
        for view in comboDetails.arrangedSubviews { comboDetails.removeArrangedSubview(view); view.removeFromSuperview() }
        let combos = chart.combinations(for: hand)
        if hand.hasSuffix("s") {
            for combo in combos {
                let view = FrequencyView()
                view.show(actions: chart.actions, frequencies: combo.frequencies, hand: combo.displayName, unavailable: combo.unavailableMessage)
                view.toolTip = combo.summary(actions: chart.actions)
                comboDetails.addArrangedSubview(view)
            }
        } else {
            for start in stride(from: 0, to: combos.count, by: 3) {
                let cells = combos[start..<min(start + 3, combos.count)].map { ComboCell(combo: $0, actions: chart.actions) }
                let gridRow = NSStackView(views: cells)
                gridRow.spacing = 6; gridRow.distribution = .fillEqually
                comboDetails.addArrangedSubview(gridRow)
                gridRow.widthAnchor.constraint(equalTo: comboDetails.widthAnchor).isActive = true
                for cell in cells { cell.heightAnchor.constraint(equalTo: cell.widthAnchor).isActive = true }
            }
        }
    }
    @objc func continueToFlop() {
        guard !busy, let handoff = pendingHandoff else { return }
        do { try beginSolve(handoff.input(flop: selectedFlop.joined(separator: ",")), handoff: handoff) }
        catch { setSource(String(describing: error)) }
    }
    @objc func startSolve() {
        guard !busy else { return }
        do {
            try beginSolve(standaloneInput())
        } catch { showError(error) }
    }
    private func standaloneInput() throws -> PostflopInput {
        try PostflopInput(board: selectedBoard.joined(separator: ","), pot: pot.stringValue,
                          stack: stack.stringValue, ip: ip.stringValue, oop: oop.stringValue)
    }
    private func prepareNodeLocks() {
        if let handoff = pendingHandoff {
            flopPicker(handoff: handoff).present(on: window) { [weak self] cards in
                guard let self = self else { return }
                self.selectedFlop = cards
                do { try self.openLockSetup(handoff.input(flop: cards.joined(separator: ",")), handoff: handoff) }
                catch { self.setSource(String(describing: error)) }
            }
        } else {
            do { try openLockSetup(standaloneInput(), handoff: nil) }
            catch { setSource(String(describing: error)) }
        }
    }
    private func openLockSetup(_ request: PostflopInput, handoff: PostflopHandoff?) throws {
        guard let home = defaultSolver(), let content = window.contentView else {
            throw Failure("Bundled solver missing. Rebuild Sui.")
        }
        let input = try configuredInput(request)
        var previous = preparedLockRequest
        previous?.nodeLocks = nil
        let locks = previous?.script() == input.script() && previous?.actionHistory == input.actionHistory ? preparedLockRequest?.nodeLocks ?? [] : []
        let editor = try NodeLockSetupEditor(input: input, home: home, locks: locks) { [weak self] locks in
            guard let self = self else { return }
            var request = input
            request.nodeLocks = locks
            try self.beginSolve(request, handoff: handoff, preparingLocks: true)
            self.preparedLockRequest = request
        }
        editor.present(in: content)
    }
    private func configuredInput(_ request: PostflopInput) throws -> PostflopInput {
        var input = request
        input.raiseLimit = raiseLimitPicker.indexOfSelectedItem
        input.betSizes = betSizeButtons.filter { $0.state == .on }.map { PostflopBetSize.allCases[$0.tag] }
        guard !input.betSizes.isEmpty else { throw Failure("Select at least one bet size before solving.") }
        guard let budget = Double(storageBudget.stringValue), budget.isFinite, budget > 0, (budget * 1024).isFinite else {
            throw Failure("Enter a positive RAM budget in GiB.")
        }
        input.storageBudgetGiB = budget
        input.lowMemory = lowMemoryEnabled
        return input
    }
    func editNodeLock(remove: Bool) {
        guard let post = postflop, let content = window.contentView else { return }
        let hand = grid.selected
        do {
            if remove {
                try beginSolve(post.inputForLock(hand: hand, mix: nil), replacing: post)
            } else if let mix = grid.chart?.frequencies[hand] {
                let options = post.actions.enumerated().map { ($0.offset, post.label($0.element), true) }
                let editor = RangeMixEditor(hand: hand, nodeLock: true, mix: post.lock(for: hand)?.mix ?? mix.map { $0 / mix.reduce(0, +) }, options: options) { [weak self] values in
                    try self?.beginSolve(post.inputForLock(hand: hand, mix: values), replacing: post)
                }
                editor.present(in: content)
            }
        } catch { setSource(String(describing: error)) }
    }
    func beginSolve(_ requestedInput: PostflopInput, handoff: PostflopHandoff? = nil, nextStreet: Bool = false, retryBudgetGiB: Double? = nil, replacing previous: Postflop? = nil, preparingLocks: Bool = false) throws {
        var input = requestedInput
        if let retryBudget = retryBudgetGiB {
            input.storageBudgetGiB = retryBudget
        } else if previous == nil && !preparingLocks {
            input = try configuredInput(input)
        }
        guard !input.betSizes.isEmpty else { throw Failure("Select at least one bet size before solving.") }
        guard let home = defaultSolver() else { throw Failure("Bundled solver missing; rebuild Sui") }
        let replacingRoot = previous == nil && !nextStreet && (retainedSolve != nil || !streetSolves.entries.isEmpty)
        if retryBudgetGiB == nil && replacingRoot && needsSolveSave {
            resolveSolveExit { [weak self] allowed in
                guard let self, allowed else { return }
                do { try self.startConfiguredSolve(input, home: home, handoff: handoff, nextStreet: false,
                                                   previous: nil, preparingLocks: preparingLocks, replacingRoot: true) }
                catch { self.setSource(String(describing: error)) }
            }
            return
        }
        try startConfiguredSolve(input, home: home, handoff: handoff, nextStreet: nextStreet,
                                 previous: previous, preparingLocks: preparingLocks, replacingRoot: replacingRoot)
    }
    private func startConfiguredSolve(_ input: PostflopInput, home: URL, handoff: PostflopHandoff?,
                                      nextStreet: Bool, previous: Postflop?, preparingLocks: Bool,
                                      replacingRoot: Bool) throws {
        storageBudget.stringValue = String(format: "%.4g", input.storageBudgetGiB)
        UserDefaults.standard.set(input.storageBudgetGiB, forKey: "solverStorageBudgetGiB")
        UserDefaults.standard.set(input.raiseLimit, forKey: "solverRaiseLimit")
        let currentSolveID = postflop.flatMap { UUID(uuidString: URL(fileURLWithPath: $0.resultPath).lastPathComponent) }
        let currentStreet = try activeStudy?.activeLine().last {
            $0.solveID == currentSolveID && $0.input.actionHistory == postflop?.input.actionHistory
        }
        let parentStudyStreetID: UUID?
        let parentID: UUID?
        if previous != nil {
            parentStudyStreetID = currentStreet?.parentID
            parentID = activeStudy?.streets.first { $0.id == parentStudyStreetID }?.solveID
        } else {
            parentStudyStreetID = nextStreet ? currentStreet?.id : nil
            parentID = nextStreet ? currentSolveID : nil
        }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("sui-solves/" + UUID().uuidString)
        betSizePicker.isHidden = true
        let control = SolverControl()
        solverControl = control
        stopNowButton.title = "Stop now"; stopNowButton.isEnabled = true; stopNowButton.isHidden = false
        resetButton.title = "Cancel"
        resetButton.isHidden=false
        busy = true; mode.isEnabled = false; tableSize.isEnabled = false; stakesPicker.isEnabled = false; resetButton.isEnabled = true
        refreshRangePicker()
        setup.isHidden = true; flopSetup.isHidden = true; clear()
        showHistory(input.actionHistory)
        sidebarScroll.isHidden = true; grid.alphaValue = 0.5
        grid.isPreview = true
        let active=try expandRange(input.oop,board: input.board)
        grid.workingEdges=rangeBorderSegments(for: Set(active.keys.compactMap { try? comboHand($0) }))
        grid.pulse=0
        let started=ProcessInfo.processInfo.systemUptime
        elapsedSolve.stringValue="0:00"; solveActivity.isHidden=false; solveSpinner.startAnimation(nil)
        grid.chart = Chart(source: "", spot: Spot(id: "", position: input.oopSeat, actions: []), note: "", actions: [], frequencies: Dictionary(uniqueKeysWithValues: hands.map { ($0, [Double]()) }))
        progressTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.status.stringValue = solverProgress(at: output)
            let seconds=max(0,Int(ProcessInfo.processInfo.systemUptime-started))
            self.elapsedSolve.stringValue=String(format: "%d:%02d",seconds/60,seconds%60)
            self.grid.pulse=(sin((ProcessInfo.processInfo.systemUptime-started)*Double.pi)+1)/2
            self.grid.needsDisplay=true
            if let frame = control.takePreview(),
               let preview = try? Postflop(input: input, output: output, preview: frame),
               let chart = try? preview.currentChart() {
                self.grid.chart = chart
            }
        }
        progressTimer = timer; RunLoop.main.add(timer, forMode: .common)
        // Written for Sui by us: keep the selected board visible during a solve.
        showBoard(input.board)
        showHandStatus(pot: input.pot, message: "Iteration 0 / 200")
        setSource("")
        source.toolTip = "Log: \(output.path)/solver.log"
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { () throws -> (solved: Postflop, persistent: Bool, notice: String?) in
                var identity: SolveIdentity?, notice: String?
                do { identity=try solveCache.identity(input: input,home: home) }
                catch { notice="Could not use solve library: " + String(describing: error) }
                if control.isCancelled { throw SolverCancelled() }
                if let identity=identity, let cached=try? solveCache.matching(identity) {
                    let solved=try Postflop(input: input,output: cached.directory)
                    if control.isCancelled { throw SolverCancelled() }
                    return (solved,true,nil)
                }
                let solved = try solvePostflop(input, home: home, output: output, control: control, livePreview: true)
                if let handoff = handoff {
                    try json(handoff).write(to: output.appendingPathComponent("preflop.json"), atomically: true, encoding: .utf8)
                }
                if control.isCancelled { throw SolverCancelled() }
                if let identity=identity {
                    do {
                        let saved=try solveCache.save(input: input,output: output,identity: identity,parentID: parentID,shouldCancel: { control.isCancelled })
                        let archived=try Postflop(input: input,output: saved.directory)
                        return (archived,true,nil)
                    } catch is SolverCancelled { throw SolverCancelled() }
                    catch { notice="Could not save solve: " + String(describing: error) }
                }
                return (solved,false,notice)
            }
            DispatchQueue.main.async { [self] in
                let pendingSave = saveAfterStop
                saveAfterStop = nil
                var canSaveResult = false
                defer {
                    if let pendingSave {
                        if canSaveResult { presentStudySave(completion: pendingSave) }
                        else { pendingSave(false) }
                    }
                }
                betSizePicker.isHidden = false
                stopNowButton.isHidden = true
                busy = false; mode.isEnabled = true; tableSize.isEnabled = true; stakesPicker.isEnabled = true; resetButton.isEnabled = true
                refreshRangePicker()
                progressTimer?.invalidate(); progressTimer = nil
                grid.alphaValue = 1; grid.isPreview = false; grid.workingEdges=[]; sidebarScroll.isHidden = false
                solveSpinner.stopAnimation(nil); solveActivity.isHidden=true
                // Stop polling before removing the active-run folder, avoiding a
                // transient zero-iteration frame after a successful archive.
                if case .success(let outcome)=result, outcome.persistent, outcome.solved.resultPath != output.path {
                    try? FileManager.default.removeItem(at: output)
                }
                if resettingSolve {
                    resettingSolve = false
                    if previous != nil || nextStreet { renderPostflop() }
                    else { restoreSetup(handoff) }
                    return
                }
                switch result {
                case .success(let outcome):
                    preparedLockRequest = nil
                    if let previous = previous {
                        do { try outcome.solved.replay(previous.actionHistory) }
                        catch { renderPostflop(); setSource(String(describing: error)); return }
                    }
                    let savedOutput=URL(fileURLWithPath: outcome.solved.resultPath)
                    // A replacement starting board is a new hand. Retain the
                    // original until the replacement has actually succeeded.
                    if replacingRoot { retainedSolve = nil; activeStudy = nil; streetSolves.reset() }
                    streetSolves.remember(input, output: savedOutput, owned: !outcome.persistent,
                                          preservingLater: streetSolves.entries[input.board.count]?.output==savedOutput && streetSolves.entries[input.board.count]?.input.actionHistory==input.actionHistory)
                    postflop = outcome.solved; pendingHandoff = nil; renderPostflop()
                    solveChanged = true
                    if outcome.persistent {
                        do { try recordStreet(input: input, output: savedOutput, handoff: handoff, parentID: parentStudyStreetID) }
                        catch { setSource("Could not save hand study: " + String(describing: error)) }
                    }
                    canSaveResult = true
                    if let notice=outcome.notice { setSource(outcome.solved.convergence + "\n" + notice) }
                case .failure(let error):
                    clear()
                    if previous != nil {
                        renderPostflop(); setSource(String(describing: error))
                    } else if nextStreet {
                        renderPostflop()
                        setSource("Could not calculate responses. Choose a card to retry.\n\n" + String(describing: error))
                    } else {
                        restoreSetup(handoff)
                        setSource(String(describing: error))
                    }
                    if pendingSave == nil, let limit = error as? SolverStorageLimit {
                        offerStorageRetry(limit, input: input, handoff: handoff, nextStreet: nextStreet, replacing: previous, preparingLocks: preparingLocks)
                    }
                }
            }
        }
    }
    private func restoreSetup(_ handoff: PostflopHandoff?) {
        clear()
        setup.isHidden = handoff != nil
        flopSetup.isHidden = handoff == nil
        if let handoff = handoff { showHandoffStatus(handoff) }
        else { showHandStatus() }
        showBoard([])
        showHistory(handoff?.actionHistory ?? [])
        if let content = window.contentView { SuiCommands.refreshButtons(in: content) }
    }
    // Written for Sui by us: approval retries the same request in a fresh directory.
    func offerStorageRetry(_ limit: SolverStorageLimit, input: PostflopInput, handoff: PostflopHandoff?, nextStreet: Bool, replacing previous: Postflop? = nil, preparingLocks: Bool = false) {
        let amount = String(format: "%.0f", limit.suggestedBudgetGiB)
        let alert = NSAlert()
        alert.messageText = "Solver RAM budget exceeded"
        alert.informativeText = String(format: "This solve needs about %.2f GiB of RAM for its strategy arrays; the RAM budget is %.4g GiB. Raise the budget to %@ GiB and retry?\n\nIf this size is too large, consider reducing the number of bet sizes.", limit.requiredGiB, limit.budgetGiB, amount)
        alert.addButton(withTitle: "Raise to \(amount) GiB and Retry")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self, !self.busy, response == .alertFirstButtonReturn else { return }
            do { try self.beginSolve(input, handoff: handoff, nextStreet: nextStreet, retryBudgetGiB: limit.suggestedBudgetGiB, replacing: previous, preparingLocks: preparingLocks) }
            catch { self.setSource(String(describing: error)) }
        }
    }
    func chooseRange(_ field: NSTextField) {
        let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { field.stringValue = url.path }
    }
    @objc func chooseIP() { chooseRange(ip) }
    @objc func chooseOOP() { chooseRange(oop) }
    @objc func showSavedSolves() {
        guard !busy else { return }
        if preflop?.isEditingRange == true {
            resolveRangeEdits { [weak self] allowed in if allowed { self?.showSavedSolves() } }
            return
        }
        guard let content = window.contentView else { return }
        do {
            let overlay = SolveLibraryView(cache: solveCache, entries: try solveCache.entries(), studies: try studyStore.entries(), players: tableSize.selectedItem?.tag ?? 6, postflop: mode.indexOfSelectedItem == 1, stakes: stakesPicker.titleOfSelectedItem ?? "NL50",
                onGTO: { [weak self] count in
                    guard let self = self else { return }
                    self.retainSolve()
                    self.tableSize.selectItem(withTag: count); self.preflop = nil; self.startNewHand()
                }, onStudy: { [weak self] study in
                    guard let self else { return }
                    // Saving from the exit prompt may have updated this very row.
                    if let current = self.activeStudy, current.id == study.id, !self.needsSolveSave {
                        try self.openStudy(current)
                    } else { try self.openStudy(study) }
                },
                onOpen: { [weak self] entry in try self?.openLegacySolve(entry) })
            overlay.beforeLoad = { [weak self] resume in self?.resolveSolveExit(completion: resume) }
            overlay.present(in: content)
        } catch { setSource(String(describing: error)) }
    }
    var hasCommandModal: Bool {
        NSApp.modalWindow != nil || window?.attachedSheet != nil || window?.contentView?.subviews.contains(where: { $0 is RangeOverlay }) == true
    }
    func canUndoEdit(redo: Bool) -> Bool {
        let focused = (NSApp.keyWindow ?? window)?.firstResponder
        if let text = focused as? NSTextView, text.isEditable {
            return redo ? (text.undoManager?.canRedo ?? false) : (text.undoManager?.canUndo ?? false)
        }
        if NSApp.modalWindow != nil || window?.attachedSheet != nil { return false }
        if let overlay = window?.contentView?.subviews.compactMap({ $0 as? RangeOverlay }).last {
            return redo ? overlay.canRedoRangeEdit : overlay.canUndoRangeEdit
        }
        guard !busy, preflop?.isEditingRange == true else { return false }
        return redo ? rangeEditHistory.canRedo : rangeEditHistory.canUndo
    }
    func undoEdit(redo: Bool) {
        guard canUndoEdit(redo: redo) else { return }
        let focused = (NSApp.keyWindow ?? window)?.firstResponder
        if let text = focused as? NSTextView, text.isEditable {
            if redo { text.undoManager?.redo() } else { text.undoManager?.undo() }
        } else if let overlay = window?.contentView?.subviews.compactMap({ $0 as? RangeOverlay }).last {
            if redo { overlay.redoRangeEdit() } else { overlay.undoRangeEdit() }
        } else if let state = redo ? rangeEditHistory.redo() : rangeEditHistory.undo() { restoreRangeEdit(state) }
    }
    func commandEnabled(_ id: SuiCommandID) -> Bool {
        if id == .editUndo || id == .editRedo { return canUndoEdit(redo: id == .editRedo) }
        guard !hasCommandModal, !resolvingSolveExit else { return false }
        let editing = preflop?.isEditingRange == true
        let ready = !busy && !editing
        switch id {
        case .editUndo, .editRedo: return false
        case .solveSave: return ready && mode.indexOfSelectedItem == 1
        case .gameOptions: return !busy && !resolvingRangeExit
        case .solveLoad: return !busy && !resolvingRangeExit
        case .rangeEdit: return ready && rangeStore != nil && (preflop?.finished == false || pendingHandoff != nil || postflop != nil || mode.indexOfSelectedItem == 1)
        case .rangeLoad: return !busy && !resolvingRangeExit && rangeStore != nil && (preflop?.finished == false || pendingHandoff != nil || postflop != nil || mode.indexOfSelectedItem == 1)
        case .rangeSave:
            return !busy && rangeStore != nil && (editing ? preflop?.hasUnsavedRangeChanges == true : (preflop?.unsavedRangeSeats.isEmpty == false || !activeStartingRangeDrafts.isEmpty))
        case .rangeUse, .rangeDiscard: return !busy && editing
        case .lockHand:
            return ready && postflop?.ending == nil && postflop?.node.decision != nil && (grid.chart?.comboWeights?[grid.selected] ?? 0) > 0
        case .unlockHand:
            guard ready, let post = postflop, post.ending == nil else { return false }
            return post.lock(for: grid.selected) != nil
        case .solverStart, .chooseBoard: return ready && !setup.isHidden && mode.indexOfSelectedItem == 1
        case .lowMemory: return ready && !betSizePicker.isHidden && mode.indexOfSelectedItem == 1
        case .chooseFlop: return ready && pendingHandoff != nil
        case .prepareLocks: return ready && (pendingHandoff != nil || (!setup.isHidden && mode.indexOfSelectedItem == 1))
        case .chooseNextCard: return ready && postflop?.needsCard == true
        case .solverStop: return busy && stopNowButton.isEnabled
        case .solverCancel: return busy && !resettingSolve
        case .historyPreflop: return !busy && !resolvingRangeExit
        case .historyFlop: return !busy && !resolvingRangeExit && streetSolves.entries[3] != nil
        case .historyTurn: return !busy && !resolvingRangeExit && streetSolves.entries[4] != nil
        case .historyRiver: return !busy && !resolvingRangeExit && streetSolves.entries[5] != nil
        case .toggleSuits: return !busy && grid.chart != nil && !selectedMix.isHidden
        }
    }
    func performCommand(_ id: SuiCommandID) {
        switch id {
        case .editUndo: undoEdit(redo: false)
        case .editRedo: undoEdit(redo: true)
        case .solveSave: saveStudy()
        case .solveLoad: showSavedSolves()
        case .gameOptions: showGameOptions()
        case .rangeEdit: editRange()
        case .rangeSave: saveRange()
        case .rangeUse:
            preflop?.applyRangeDraft()
            rangeEditHistory.removeAll()
            renderPreflop()
        case .rangeLoad: loadRanges()
        case .rangeDiscard: discardRangeChanges()
        case .solverCancel: requestCancelRun()
        case .prepareLocks: prepareNodeLocks()
        case .lockHand: editNodeLock(remove: false)
        case .unlockHand: editNodeLock(remove: true)
        case .solverStart: startSolve()
        case .lowMemory: lowMemoryEnabled.toggle()
        case .solverStop: stopNow()
        case .chooseBoard: chooseBoard()
        case .chooseFlop: chooseFlop()
        case .chooseNextCard: dealCard()
        case .historyPreflop: rewind(to: 0)
        case .historyFlop: rewind(to: 3)
        case .historyTurn: rewind(to: 4)
        case .historyRiver: rewind(to: 5)
        case .toggleSuits: suitCombosExpanded.toggle(); updateDetail()
        }
    }
    func refreshRangePicker() {
        let editing = preflop?.isEditingRange == true
        grid.allowsGroupSelection = editing
        commands.refreshShortcuts()
        savedSolvesButton.isEnabled = commandEnabled(.solveLoad)
        saveRangeButton.isHidden = !editing || preflop?.hasUnsavedRangeChanges != true
        saveRangeButton.isEnabled = commandEnabled(.rangeSave)
        saveStudyButton.isHidden = mode.indexOfSelectedItem != 1
        saveStudyButton.isEnabled = commandEnabled(.solveSave)
        rangeButton.isHidden = editing
        rangeButton.isEnabled = !busy && rangeStore != nil
        rakePicker.isEnabled = !busy && !resolvingRangeExit
        rakePicker.setEnabled((tableSize.selectedItem?.tag ?? 6) == 6, forSegment: 1)
        rakePicker.selectedSegment = stakesPicker.indexOfSelectedItem
        discardRangeButton.isHidden = !editing
        mode.isEnabled = !busy && !resolvingRangeExit
        tableSize.isEnabled = mode.isEnabled
        resetButton.isHidden = !busy && !editing
        commands.bind(resetButton, to: busy ? .solverCancel : .rangeUse)
        resetButton.title = busy ? (resettingSolve ? "Cancelling…" : "Cancel") : "Use range"
        rangeButton.toolTip = rangeStoreError.map { String(describing: $0) }
        for view in setup.arrangedSubviews + flopSetup.arrangedSubviews {
            if let button = view as? NSButton, let value = button.identifier?.rawValue, let id = SuiCommandID(rawValue: value) { button.isEnabled = commandEnabled(id) }
        }
    }
    var chooseRangeEdit: (String) -> Bool? = chooseSavedRangeTarget
    private func editRange() {
        guard let pre = preflop, !pre.finished, postflop == nil else { showStartingRanges(); return }
        do {
            try pre.beginRangeEdit()
            rangeEditHistory.removeAll()
            renderPreflop()
        } catch { setSource(String(describing: error)) }
    }
    private var activeStartingRangeDrafts: [String: StartingRangePresetDraft] {
        guard postflop == nil, pendingHandoff == nil else { return startingRangeDrafts }
        // A directly edited setup field supersedes the last range applied by the modal editor.
        return startingRangeDrafts.filter { seat, draft in
            let field = seat == "OOP" ? oop : ip
            if field.stringValue == rangeText(draft.range) { return true }
            let actual = try? parseRange(field.stringValue).filter { $0.value != 0 }
            return actual == draft.range.filter { $0.value != 0 }
        }
    }
    private func saveRange() {
        if preflop?.isEditingRange == true { presentRangeSave { _ in }; return }
        let seats = preflop?.unsavedRangeSeats ?? []
        let startingSeats = activeStartingRangeDrafts.keys.sorted()
        let choices = seats.map { (seat: $0, starting: false) } + startingSeats.map { (seat: $0, starting: true) }
        guard !choices.isEmpty else { return }
        var index = 0
        if choices.count > 1 {
            let picker = NSAlert()
            picker.messageText = "Save range"
            let positions = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 180, height: 26))
            for choice in choices {
                positions.addItem(withTitle: "\(choice.seat) · \(choice.starting ? "Starting range" : "Preflop")")
            }
            positions.setAccessibilityLabel("Player range")
            picker.accessoryView = positions
            picker.addButton(withTitle: "Continue")
            picker.addButton(withTitle: "Cancel")
            guard picker.runModal() == .alertFirstButtonReturn else { return }
            index = positions.indexOfSelectedItem
        }
        let choice = choices[index]
        if choice.starting { presentStartingRangeSave(seat: choice.seat) }
        else { presentRangeSave(seat: choice.seat) { _ in } }
    }
    func presentRangeSave(seat: String? = nil, completion: @escaping (Bool) -> Void) {
        guard let pre = preflop, let seat = seat ?? pre.actor, let profile = pre.rangeProfiles[seat],
              let content = window?.contentView else { completion(false); return }
        let editing = pre.isEditingRange
        guard let key = editing ? pre.decisionKey : profile.unsavedDecisions?.last else { completion(false); return }
        let updatesSource = profile.sourceProfileID != nil &&
            (profile.importedDecisionKey.map { $0 == key } ?? (key == pre.decisionKey))
        var makeCopy = profile.sourceProfileID != nil && !updatesSource
        if updatesSource || (profile.saved && profile.sourceProfileID == nil) {
            guard let editOriginal = chooseRangeEdit(profile.name) else { completion(false); return }
            makeCopy = !editOriginal
        }
        let editor = RangeNameEditor(value: !makeCopy && (profile.saved || updatesSource) ? profile.name : "") { [weak self, weak pre] name in
            guard let self = self, let pre = pre, let store = self.rangeStore else { throw Failure("Saved range store unavailable") }
            guard let original = pre.rangeProfiles[seat] else { throw Failure("No range selected") }
            var current = original
            if makeCopy {
                current.id = UUID()
                current.sourceProfileID = nil
                current.sourceDecisionKey = nil
                current.importedDecisionKey = nil
            }
            let saved = try store.saveEdited(current, decisionKey: key, name: name, library: self.preflopLibraryURL)
            pre.rangeProfiles[seat] = saved
            do { try self.persistStudy() }
            catch { pre.rangeProfiles[seat] = original; throw error }
            if editing { try pre.finishRangeEdit(saved); self.rangeEditHistory.removeAll() }
            if self.postflop != nil { self.renderPostflop() }
            else if self.pendingHandoff == nil { self.renderPreflop() }
            else { self.refreshRangePicker() }
        }
        editor.onFinish = completion
        editor.present(in: content); window?.makeFirstResponder(editor.name)
    }
    func resolveRangeEdits(completion: @escaping (Bool) -> Void) {
        guard !resolvingRangeExit else { completion(false); return }
        resolvingRangeExit = true
        var completed = false
        func finish(_ allowed: Bool) {
            guard !completed else { return }; completed = true
            resolvingRangeExit = false
            if let content = window?.contentView { SuiCommands.refreshButtons(in: content) }
            completion(allowed)
        }
        func overlays() -> [RangeOverlay] { window?.contentView?.subviews.compactMap { $0 as? RangeOverlay } ?? [] }
        func discard() {
            for overlay in overlays().reversed() { overlay.dismissWithoutPrompt() }
            if preflop?.isEditingRange == true { discardRangeChanges() }
            finish(true)
        }
        func saveNext() {
            if let overlay = overlays().last {
                if overlay.hasUnsavedChanges || overlay is RangeNameEditor {
                    overlay.saveDraftForExit { saved in if saved { saveNext() } else { finish(false) } }
                } else { overlay.dismissWithoutPrompt(); saveNext() }
                return
            }
            guard preflop?.isEditingRange == true else { finish(true); return }
            if preflop?.hasUnsavedRangeChanges == true { presentRangeSave(completion: finish) }
            else { useUnchangedRange(); finish(true) }
        }
        let dirty = preflop?.hasUnsavedRangeChanges == true || overlays().contains { $0.hasUnsavedChanges }
        guard dirty else {
            for overlay in overlays().reversed() { overlay.dismissWithoutPrompt() }
            useUnchangedRange(); finish(true); return
        }
        switch chooseDraftExit("Save range changes?") {
        case .save: saveNext()
        case .discard: discard()
        case .cancel: finish(false)
        }
    }
    private func useUnchangedRange() {
        guard let pre = preflop, pre.isEditingRange else { return }
        do { try pre.useRangeWithoutSaving(); rangeEditHistory.removeAll(); renderPreflop() }
        catch { setSource(String(describing: error)) }
    }
    @objc func discardRangeChanges() {
        guard !busy, let pre=preflop else { return }
        pre.discardRangeEdit(); rangeEditHistory.removeAll(); renderPreflop()
    }
    func rangeEditState() -> PreflopEditState {
        PreflopEditState(profiles: preflop?.rangeProfiles ?? [:], selection: grid.selectedHands, focus: grid.selected)
    }
    func performRangeEdit(_ edit: () throws -> Void) throws {
        let before = rangeEditState()
        do { try edit() }
        catch { preflop?.rangeProfiles = before.profiles; throw error }
        let after = rangeEditState()
        if before.profiles != after.profiles { rangeEditHistory.record(before: before, after: after) }
        renderPreflop()
    }
    func restoreRangeEdit(_ state: PreflopEditState) {
        preflop?.rangeProfiles = state.profiles
        grid.selected = state.focus; grid.selectedHands = state.selection
        renderPreflop()
    }
    func editRangeHand(_ hand: String) {
        guard !busy, postflop == nil, let pre = preflop, pre.isEditingRange, !pre.finished, let content = window.contentView else { return }
        let selection = grid.selectedHands.contains(hand) ? grid.selectedHands : [hand]
        do {
            let editor = RangeMixEditor(hand: hand, selection: selection, mix: try pre.editableGroupMix(selection), options: pre.rangeEditorOptions) { [weak self, weak pre] mix in
                guard let self = self, let pre = pre else { return }
                try self.performRangeEdit { try pre.setMix(mix, for: selection) }
            }
            editor.present(in: content)
        } catch { setSource(String(describing: error)) }
    }
    private func preflopLibraryURL(_ stakes: String) -> URL {
        if stakes == "NL500" { return root }
        // The NL500 root is solver/ranges/qb_ranges/<pack>.
        return root.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("preflop")
    }
    func preflopLibrary(_ players: Int, stakes: String? = nil) throws -> Preflop {
        let stakes = stakes ?? stakesPicker.titleOfSelectedItem ?? "NL50"
        return try Preflop(root: preflopLibraryURL(stakes), players: players, stakes: stakes)
    }
    @objc func changeRake() {
        gamePopover.close()
        guard !busy else { return }
        let requested = rakePicker.selectedSegment
        rakePicker.selectedSegment = stakesPicker.indexOfSelectedItem
        resolveRangeEdits { [weak self] allowed in
            guard let self, allowed else { return }
            self.retainSolve()
            self.rakePicker.selectedSegment = requested
            self.stakesPicker.selectItem(at: requested)
            self.preflop = nil
            self.startNewHand()
        }
    }
    func applyLoadedRange(_ mixes: [String:[Double]], name: String, source: PreflopRangeProfile?, key: String?) throws {
        guard let pre = preflop else { throw Failure("No active player") }
        let wasEditing = pre.isEditingRange, before = pre.rangeProfiles
        do {
            if !wasEditing { try pre.beginRangeEdit() }
            try pre.importMixes(mixes, name: name, source: source, sourceKey: key)
            try pre.useRangeWithoutSaving()
            rangeEditHistory.removeAll(); renderPreflop()
        } catch {
            if !wasEditing { pre.discardRangeEdit() }
            pre.rangeProfiles = before; throw error
        }
    }
    @objc func loadRanges() {
        guard !busy, let content = window.contentView else { return }
        if let pre = preflop, !pre.finished, postflop == nil {
            if pre.isEditingRange && pre.hasUnsavedRangeChanges {
                resolveRangeEdits { [weak self] allowed in if allowed { self?.loadRanges() } }; return
            }
            let picker = RangePresetPicker(players: pre.players, stakes: pre.stakes, position: pre.actor, profiles: rangeStore?.ranges ?? [], makePreflop: { [weak self] count, rake in
                guard let self = self else { throw Failure("Window closed") }; return try self.preflopLibrary(count, stakes: rake)
            }) { [weak self] mixes, name, source, key in
                guard let self = self else { return }
                try self.applyLoadedRange(mixes, name: name, source: source, key: key)
            }
            picker.present(in: content); return
        }
        showStartingRanges(loading: true)
    }
    private func showStartingRanges(loading: Bool = false) {
        guard !busy, let content = window.contentView else { return }
        do {
            let original = pendingHandoff ?? (postflop == nil ? nil : activeStudy?.handoff ?? streetSolves.entries[3].map {
                PostflopHandoff(oopSeat: $0.input.oopSeat, ipSeat: $0.input.ipSeat, pot: $0.input.pot, stack: $0.input.stack, oopRange: $0.input.oop, ipRange: $0.input.ip, history: [], rangeSources: [:], actionHistory: $0.input.actionHistory)
            })
            let sourceRanges: [String:[String:Double]]
            if let original = original { sourceRanges = [original.oopSeat: original.oopRange, original.ipSeat: original.ipRange] }
            else { sourceRanges = ["OOP": try parseRange(oop.stringValue.isEmpty ? "AA" : oop.stringValue), "IP": try parseRange(ip.stringValue.isEmpty ? "KK" : ip.stringValue)] }
            // Preserve exact suit-combo weights; the class editor is only used
            // for class ranges. Do not silently flatten a saved combo strategy.
            guard sourceRanges.values.allSatisfy({ Set($0.keys).isSubset(of: Set(hands)) }) else { throw Failure("Exact combo ranges are retained in this solve. Rewind to preflop to edit player ranges.") }
            let editor = ActiveRangesEditor(ranges: sourceRanges, pendingPresets: activeStartingRangeDrafts, showsLoadControls: loading, players: tableSize.selectedItem?.tag ?? 6, stakes: stakesPicker.titleOfSelectedItem ?? "NL50", profiles: rangeStore?.ranges ?? [], makePreflop: { [weak self] count, rake in
                guard let self = self else { throw Failure("Window closed") }; return try self.preflopLibrary(count, stakes: rake)
            }, onSave: { [weak self] seat, range, name, origin, sourceKey, category in
                guard let self = self else { throw Failure("Window closed") }
                try self.storeStartingRange(seat: seat, range: range, name: name, origin: origin, sourceKey: sourceKey, category: category)
                if self.startingRangeDrafts[seat]?.range.filter({ $0.value != 0 }) == range.filter({ $0.value != 0 }) {
                    self.startingRangeDrafts[seat] = nil
                }
            }, onApply: { [weak self] ranges in
                guard let self = self else { return }
                if let original = original {
                    guard let oop = ranges[original.oopSeat], let ip = ranges[original.ipSeat], oop.values.contains(where: { $0 > 0 }), ip.values.contains(where: { $0 > 0 }) else { throw Failure("Both players need a nonempty range") }
                    let edited = PostflopHandoff(oopSeat: original.oopSeat, ipSeat: original.ipSeat, pot: original.pot, stack: original.stack, oopRange: oop, ipRange: ip, history: original.history, rangeSources: original.rangeSources, actionHistory: original.actionHistory)
                    self.retainSolve()
                    self.pendingHandoff = edited; self.postflop = nil; self.showBoard([])
                    self.setup.isHidden = true; self.flopSetup.isHidden = false; self.betSizePicker.isHidden = false
                    if self.retainedSolve == nil { self.activeStudy?.handoff = edited }
                    self.clear(); self.showHistory(edited.actionHistory); self.showHandoffStatus(edited)
                } else {
                    self.oop.stringValue = rangeText(ranges["OOP"] ?? [:])
                    self.ip.stringValue = rangeText(ranges["IP"] ?? [:])
                }
            })
            editor.skipUnchangedApply = postflop != nil
            editor.onApplyPresets = { [weak self] drafts in
                guard let self = self else { return }
                self.startingRangeDrafts = drafts
                do { try self.persistStudy() }
                catch { self.setSource(String(describing: error)) }
            }
            editor.present(in: content)
        } catch { setSource(String(describing: error)) }
    }
    private func presentStartingRangeSave(seat: String) {
        guard let draft = activeStartingRangeDrafts[seat], let content = window.contentView else { return }
        var origin = draft.origin
        if let source = origin {
            guard let update = chooseRangeEdit(source.profile.name) else { return }
            if !update { origin = nil }
        }
        let editor = RangeNameEditor(value: origin?.profile.name ?? "", title: "Save \(seat) range") { [weak self] name in
            guard let self = self else { throw Failure("Window closed") }
            try self.storeStartingRange(seat: seat, range: draft.range, name: name, origin: origin?.profile,
                                        sourceKey: origin?.key, category: origin?.category ?? 0)
            self.startingRangeDrafts[seat] = nil
            do { try self.persistStudy() }
            catch { self.setSource(String(describing: error)) }
        }
        editor.present(in: content)
    }
    private func storeStartingRange(seat: String, range: [String:Double], name: String,
                                    origin: PreflopRangeProfile?, sourceKey: String?, category: Int) throws {
        guard let store = rangeStore else { throw Failure("Range library unavailable") }
        if let origin = origin, let key = sourceKey {
            guard var original = store.ranges.first(where: { $0.id == origin.id }), let oldMixes = original.decisions[key] else { throw Failure("The source range is missing. Save a copy instead.") }
            let source = try self.preflopLibrary(original.scope.players, stakes: original.scope.stakes)
            source.rangeProfiles[original.scope.position] = original; try source.replayDecision(key)
            let legal = source.editableActions
            let chosen = (category == 0 ? [3] : (category == 1 ? [1,2] : [1,2,3])).filter { legal[$0] }
            let other = (0..<4).filter { legal[$0] && !chosen.contains($0) }
            guard !chosen.isEmpty else { throw Failure("This action is unavailable in the source range") }
            original.decisions[key] = Dictionary(uniqueKeysWithValues: hands.map { hand in
                let value = range[hand] ?? 0, old = oldMixes[hand] ?? [1,0,0,0]
                var mix = [Double](repeating: 0, count: 4)
                for (indices, total) in [(chosen, value), (other, 1 - value)] {
                    let sum = indices.reduce(0.0) { $0 + old[$1] }
                    for (offset,index) in indices.enumerated() { mix[index] = sum > 0 ? total * old[index] / sum : (offset == 0 ? total : 0) }
                }
                return (hand,mix)
            })
            try store.save(original, name: name); return
        }
        let scope = PreflopRangeScope(players: self.tableSize.selectedItem?.tag ?? 6, position: seat == "IP" ? ((self.tableSize.selectedItem?.tag ?? 6) == 2 ? "SB" : "BTN") : (seat == "OOP" ? "BB" : seat), stakes: self.stakesPicker.titleOfSelectedItem ?? "NL50")
        var profile = PreflopRangeProfile(scope: scope)
        profile.decisions[""] = Dictionary(uniqueKeysWithValues: hands.map { hand in let value = range[hand] ?? 0; return (hand, [1-value,0,0,value]) })
        try store.save(profile, name: name)
    }
    func studySnapshot(name: String) throws -> HandStudy {
        let pre = retainedSolve == nil ? preflop : retainedSolve?.pre
        let handoff = retainedSolve == nil ? pendingHandoff : nil
        let actions = solvedDecision?.actionHistory ?? handoff?.actionHistory ?? pre?.actionHistory ?? []
        let players = retainedSolve?.players ?? pre?.players ?? tableSize.selectedItem?.tag ?? 6
        let stakes = retainedSolve?.stakes ?? pre?.stakes ?? stakesPicker.titleOfSelectedItem ?? "NL50"
        var study = activeStudy ?? HandStudy(name: name, players: players, stakes: stakes, profiles: pre?.rangeProfiles ?? [:], preflopActions: actions.filter { $0.street == "Preflop" }, handoff: handoff)
        study.name = name; study.updated = Date(); study.history = actions
        let drafts = retainedSolve?.drafts ?? activeStartingRangeDrafts
        study.startingRangeDrafts = drafts.isEmpty ? nil : drafts
        if let pre { study.profiles = pre.rangeProfiles; study.preflopActions = pre.actionHistory }
        if let handoff { study.handoff = handoff }
        if let post = solvedDecision {
            study.currentSolveID = UUID(uuidString: URL(fileURLWithPath: post.resultPath).lastPathComponent)
            study.currentStreetID = study.streets.last(where: { $0.solveID == study.currentSolveID && $0.input.script() == post.input.script() && $0.input.actionHistory == post.input.actionHistory })?.id
            let line = try study.activeLine()
            if let index = line.firstIndex(where: { $0.id == study.currentStreetID }) {
                if index + 1 < line.count && !line[index + 1].input.actionHistory.starts(with: study.history) { study.lineTipID = study.currentStreetID }
            } else { study.lineTipID = study.currentStreetID }
        } else { study.currentSolveID = nil; study.currentStreetID = nil }
        return study
    }
    // A CLI solve or a failed automatic archive can still be displayed from
    // its run directory. Never publish a hand pointing at a temporary UUID.
    private func archiveCurrentStreetIfNeeded() throws {
        guard let post = solvedDecision else { return }
        let source = URL(fileURLWithPath: post.resultPath)
        if source.deletingLastPathComponent().standardizedFileURL.path == solveCache.directory.standardizedFileURL.path,
           let id = UUID(uuidString: source.lastPathComponent),
           activeStudy?.streets.contains(where: { $0.solveID == id }) == true {
            guard let entry = try solveCache.entries().first(where: { $0.id == id }) else {
                throw Failure("Saved street is missing")
            }
            try solveCache.validate(entry)
            return
        }
        let parent = try activeStudy?.activeLine().last {
            $0.input.board.count < post.input.board.count && post.input.actionHistory.starts(with: $0.input.actionHistory)
        }
        let identity = try SolveCache.identity(input: post.input, engine: "imported-unknown", options: "imported")
        let entry = try solveCache.save(input: post.input, output: source, identity: identity,
                                        imported: true, parentID: parent?.solveID)
        let archived = try Postflop(input: post.input, output: entry.directory)
        try archived.replay(post.actionHistory)
        streetSolves.remember(post.input, output: entry.directory, owned: false)
        if retainedSolve != nil { retainedSolve?.post = archived }
        else { postflop = archived }
        try recordStreet(input: post.input, output: entry.directory, handoff: nil, parentID: parent?.id)
    }
    func persistStudy() throws {
        guard retainedSolve == nil, let active = activeStudy else { return }
        if !active.streets.isEmpty { solveChanged = true }
        let study = try studySnapshot(name: active.name); try studyStore.save(study); activeStudy = study
    }
    @objc func saveStudy() {
        guard commandEnabled(.solveSave) else { return }
        presentStudySave { _ in }
    }
    private func presentStudySave(completion: @escaping (Bool) -> Void) {
        guard let content = window.contentView else { completion(false); return }
        if let existing = solveNameEditor, existing.superview != nil {
            let before = existing.onFinish
            existing.onFinish = { saved in before?(saved); completion(saved) }
            window.makeFirstResponder(existing.name)
            return
        }
        let editor = RangeNameEditor(value: activeStudy?.name ?? "", title: "Save solve") { [weak self] name in
            guard let self else { throw Failure("Window closed") }
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure("Enter a solve name") }
            try self.archiveCurrentStreetIfNeeded()
            var study = try self.studySnapshot(name: name)
            if self.preflop == nil && study.handoff == nil && study.streets.isEmpty {
                let input = try PostflopInput(board: self.selectedBoard.joined(separator: ","), pot: self.pot.stringValue, stack: self.stack.stringValue, ip: self.ip.stringValue, oop: self.oop.stringValue)
                study.handoff = PostflopHandoff(oopSeat: input.oopSeat, ipSeat: input.ipSeat, pot: input.pot, stack: input.stack, oopRange: input.oop, ipRange: input.ip, history: [], rangeSources: [:], actionHistory: [])
            }
            try self.studyStore.save(study); self.activeStudy = study
            self.solveChanged = false
        }
        solveNameEditor = editor
        editor.onFinish = completion
        editor.present(in: content); window.makeFirstResponder(editor.name)
    }
    func recordStreet(input: PostflopInput, output: URL, handoff: PostflopHandoff?, parentID: UUID?) throws {
        guard let id = UUID(uuidString: output.lastPathComponent) else { throw Failure("Strategy was not archived") }
        var study = try studySnapshot(name: activeStudy?.name ?? input.board.prefix(3).map(cardDisplay).joined(separator: " "))
        if study.handoff == nil {
            study.handoff = handoff ?? PostflopHandoff(oopSeat: input.oopSeat, ipSeat: input.ipSeat, pot: input.pot, stack: input.stack, oopRange: input.oop, ipRange: input.ip, history: [], rangeSources: [:], actionHistory: input.actionHistory)
        }
        let street: StudyStreet
        if let existing = study.streets.last(where: { $0.parentID == parentID && $0.solveID == id && $0.input.actionHistory == input.actionHistory && $0.input.script() == input.script() }) { street = existing }
        else { street = StudyStreet(parentID: parentID, solveID: id, input: input); study.streets.append(street) }
        let line = try study.activeLine()
        if study.lineTipID == nil || !line.contains(where: { $0.id == street.id }) { study.lineTipID = street.id }
        study.currentStreetID = street.id
        study.currentSolveID = id; study.history = solvedDecision?.actionHistory ?? input.actionHistory
        activeStudy = study
        solveChanged = true
        try studyStore.save(study)
    }
    func openLegacySolve(_ entry: SavedSolve) throws {
        try solveCache.validate(entry)
        let lineage = try solveCache.lineage(of: entry)
        let first = lineage.first ?? entry
        let preActions = first.manifest.input.actionHistory.filter { $0.street == "Preflop" }
        var study = HandStudy(name: first.manifest.input.board.map(cardDisplay).joined(separator: " "), players: max(2, Set(preActions.map { $0.seat }).count), stakes: "NL50", profiles: [:], preflopActions: preActions, handoff: nil)
        for entry in lineage { study.streets.append(StudyStreet(parentID: study.streets.last?.id, solveID: entry.id, input: entry.manifest.input)) }
        study.currentStreetID = study.streets.last?.id; study.lineTipID = study.currentStreetID
        study.currentSolveID = entry.id; study.history = entry.manifest.input.actionHistory
        // Legacy files have no dependable preflop-library metadata. Keep their
        // exact ranges but do not invent a preflop replay using another library.
        study.preflopActions = []
        study.handoff = PostflopHandoff(oopSeat: first.manifest.input.oopSeat, ipSeat: first.manifest.input.ipSeat, pot: first.manifest.input.pot, stack: first.manifest.input.stack, oopRange: first.manifest.input.oop, ipRange: first.manifest.input.ip, history: [], rangeSources: [:], actionHistory: first.manifest.input.actionHistory)
        try openStudy(study); try studyStore.save(study)
    }
    func openStudy(_ study: HandStudy) throws {
        let index = Dictionary(uniqueKeysWithValues: try solveCache.entries().map { ($0.id, $0) })
        var restoredEntries = [(StudyStreet,SavedSolve)]()
        for street in try study.activeLine() {
            guard let entry = index[street.solveID] else { throw Failure("A saved street is missing") }
            try solveCache.validate(entry)
            let identity = try SolveCache.identity(input: street.input, engine: entry.manifest.identity.engine, options: entry.manifest.identity.options)
            guard identity == entry.manifest.identity else { throw Failure("Saved hand ranges do not match its strategy") }
            restoredEntries.append((street,entry))
        }
        let restoredPre: Preflop?
        if !study.preflopActions.isEmpty || study.streets.isEmpty && study.handoff == nil {
            let pre = try preflopLibrary(study.players, stakes: study.stakes)
            pre.rangeProfiles = study.profiles
            while pre.actionHistory.count < study.preflopActions.count { try pre.advance(study.preflopActions[pre.actionHistory.count].action) }
            restoredPre = pre
        } else { restoredPre = nil }
        let selected = restoredEntries.last { (study.currentStreetID == nil || $0.0.id == study.currentStreetID) && $0.0.solveID == study.currentSolveID && study.history.starts(with: $0.0.input.actionHistory) }
        let restoredPost = try selected.map { street, entry -> Postflop in
            let post = try Postflop(input: street.input, output: entry.directory); try post.replay(study.history); return post
        }
        guard restoredPost != nil || restoredPre?.finished == false || study.handoff != nil else {
            throw Failure("Study has no decisions")
        }
        if study.streets.isEmpty { retainSolve() }
        if !study.streets.isEmpty || retainedSolve == nil {
            retainedSolve = nil
            solveChanged = false
            activeStudy = study
            streetSolves.reset()
            for (street,entry) in restoredEntries { streetSolves.remember(street.input, output: entry.directory, owned: false, preservingLater: true) }
        }
        rangeEditHistory.removeAll()
        startingRangeDrafts = study.startingRangeDrafts ?? [:]; preparedLockRequest = nil
        preflop = restoredPre; postflop = restoredPost; pendingHandoff = nil
        if !study.streets.isEmpty && restoredPost == nil { retainSolve() }
        tableSize.selectItem(withTag: study.players); stakesPicker.selectItem(withTitle: study.stakes)
        if let post = restoredPost {
            mode.selectItem(at: 1); setup.isHidden = true; flopSetup.isHidden = true; restoreSolveSettings(post.input); renderPostflop()
        } else if let pre = restoredPre, !pre.finished {
            mode.selectItem(at: 0); setup.isHidden = true; flopSetup.isHidden = true; betSizePicker.isHidden = true; showBoard([]); renderPreflop()
        } else if let handoff = study.handoff {
            mode.selectItem(at: 1); pendingHandoff = handoff; setup.isHidden = true; flopSetup.isHidden = false; betSizePicker.isHidden = false
            clear(); showBoard([]); showHistory(handoff.actionHistory)
            showHandoffStatus(handoff)
        } else { throw Failure("Study has no decisions") }
    }
    func rewindAction(_ index: Int) {
        guard !busy else { return }
        if preflop?.isEditingRange == true {
            resolveRangeEdits { [weak self] allowed in if allowed { self?.rewindAction(index) } }
            return
        }
        let history = postflop?.actionHistory ?? pendingHandoff?.actionHistory ?? preflop?.actionHistory ?? []
        guard history.indices.contains(index) else { return }
        do {
            let action = history[index]
            if action.street == "Preflop" {
                guard let pre = preflop else { throw Failure("This older solve has no preflop decision tree. Its starting ranges are available through Edit range.") }
                let restored = try pre.rewound(to: index)
                retainSolve()
                preflop = restored; postflop = nil; pendingHandoff = nil
                mode.selectItem(at: 0); setup.isHidden = true; flopSetup.isHidden = true; betSizePicker.isHidden = true; showBoard([]); renderPreflop()
            } else {
                guard let entry = streetSolves.entries[action.board.count] else { throw Failure("No saved strategy for this decision") }
                let post = try Postflop(input: entry.input, output: entry.output)
                try post.replay(Array(history.prefix(index)))
                returnToSolve(post)
            }
        } catch { setSource(String(describing: error)) }
    }
    func restoreSolveSettings(_ input: PostflopInput) {
        storageBudget.stringValue = String(format: "%.4g", input.storageBudgetGiB)
        lowMemoryEnabled = input.lowMemory ?? usesCompactRiver(launchSolverOptions)
        raiseLimitPicker.selectItem(at: input.raiseLimit)
        for button in betSizeButtons { button.state = input.betSizes.contains(PostflopBetSize.allCases[button.tag]) ? .on : .off }
    }
    func rewind(to street: Int) {
        guard !busy else { return }
        if preflop?.isEditingRange == true {
            resolveRangeEdits { [weak self] allowed in if allowed { self?.rewind(to: street) } }
            return
        }
        do {
            if street == 0 {
                let first = try preflop?.rewound(to: 0) ?? preflopLibrary(tableSize.selectedItem?.tag ?? 6)
                retainSolve()
                preflop = first; postflop = nil; pendingHandoff = nil
                setup.isHidden = true; flopSetup.isHidden = true; betSizePicker.isHidden = true
                mode.selectItem(at: 0); showBoard([]); renderPreflop()
            } else if let entry = streetSolves.entries[street] {
                returnToSolve(try Postflop(input: entry.input, output: entry.output))
            }
        } catch { setSource(String(describing: error)) }
    }
    @objc func stopNow() {
        guard busy else { return }
        do {
            try solverControl.finish()
            stopNowButton.title = "Stopping…"; stopNowButton.isEnabled = false
        } catch { showError(error) }
    }
    var hasRangeDrafts: Bool {
        preflop?.isEditingRange == true || window?.contentView?.subviews.compactMap({ $0 as? RangeOverlay }).contains(where: { $0.hasUnsavedChanges }) == true
    }
    private var needsExitDecision: Bool {
        !closingAfterApproval && (hasRangeDrafts || resolvingRangeExit || resolvingSolveExit ||
                                needsSolveSave || busy || solveNameEditor?.superview != nil)
    }
    func resolveHandExit(completion: @escaping (Bool) -> Void) {
        guard !resolvingRangeExit && !resolvingSolveExit else { completion(false); return }
        guard hasRangeDrafts else { resolveSolveExit(completion: completion); return }
        resolveRangeEdits { [weak self] allowed in
            guard let self, allowed else { completion(false); return }
            self.resolveSolveExit(completion: completion)
        }
    }
    func resolveSolveExit(completion: @escaping (Bool) -> Void) {
        guard !resolvingSolveExit else { completion(false); return }
        guard needsSolveSave || busy || solveNameEditor?.superview != nil else { completion(true); return }
        resolvingSolveExit = true
        func finish(_ allowed: Bool) {
            resolvingSolveExit = false
            if let content = window?.contentView { SuiCommands.refreshButtons(in: content) }
            completion(allowed)
        }
        switch chooseSolveExit(busy ? "Stop and save this solve?" : "Save this solve?") {
        case .cancel: finish(false)
        case .discard:
            solveNameEditor?.dismissWithoutPrompt()
            finish(true)
        case .save:
            if busy {
                do {
                    try solverControl.finish()
                    saveAfterStop = finish
                    stopNowButton.title = "Stopping…"; stopNowButton.isEnabled = false
                } catch { setSource(String(describing: error)); finish(false) }
            } else { presentStudySave(completion: finish) }
        }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard needsExitDecision else { return true }
        resolveHandExit { [weak self, weak sender] allowed in
            guard let self, allowed else { return }
            self.closingAfterApproval = true
            DispatchQueue.main.async { [weak sender] in sender?.performClose(nil) }
        }
        return false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard needsExitDecision else { return .terminateNow }
        guard !resolvingSolveExit && !resolvingRangeExit else { return .terminateCancel }
        DispatchQueue.main.async { [weak self] in
            guard let self else { sender.reply(toApplicationShouldTerminate: false); return }
            self.resolveHandExit { allowed in sender.reply(toApplicationShouldTerminate: allowed) }
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) { progressTimer?.invalidate(); solverControl.cancel() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
