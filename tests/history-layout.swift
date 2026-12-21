import AppKit
import CoreText

@main struct HistoryLayoutChecks {
    static func main() {
        _ = NSApplication.shared
        // Seats share a square and a tall ink height. Wide labels narrow to fit.
        let seat = SeatTile(frame: NSRect(origin: .zero, size: SeatTile.size))
        assert(SeatTile.size.width == SeatTile.size.height)
        let tilePixels = Int(SeatTile.size.width * 2)
        func render(_ draw: () -> Void) -> NSBitmapImageRep {
            let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: tilePixels, pixelsHigh: tilePixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
            let context = NSGraphicsContext.current!.cgContext
            context.translateBy(x: 0, y: CGFloat(tilePixels))
            context.scaleBy(x: 2, y: -2)
            draw()
            return image
        }

        for label in ["LJ", "HJ", "UTG", "UTG+1", "UTG+2"] {
            seat.show(label, acting: true)
            assert(seat.intrinsicContentSize == SeatTile.size)
            assert(seat.accessibilityLabel() == "\(label) to act")
            let image = render { seat.draw(seat.bounds) }
            var ink = NSRect.null
            for y in 0..<tilePixels {
                for x in 0..<tilePixels {
                    guard let pixel = image.colorAt(x: x, y: y), pixel.alphaComponent > 0.95,
                          min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent) > 0.8 else { continue }
                    ink = ink.union(NSRect(x: x, y: y, width: 1, height: 1))
                }
            }
            let text = NSAttributedString(string: label, attributes: [.font: SeatTile.font])
            let natural = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(text), .useGlyphPathBounds)
            let height = SeatTile.size.height - 8
            let width = min(SeatTile.size.width - 2, natural.width * height / natural.height)
            assert(abs(ink.width - width * 2) <= 3, "\(label) did not fit the badge width: \(ink)")
            assert(abs(ink.height - height * 2) <= 3, "\(label) did not keep the common height: \(ink)")
        }

        func badgeColor(over surface: NSColor) -> NSColor {
            let image = render { SeatTile.draw("LJ", in: seat.bounds, over: surface) }
            return image.colorAt(x: tilePixels / 2, y: 4)!
        }
        let windowShade = badgeColor(over: SuiStyle.background)
        let foldShade = badgeColor(over: color("Fold"))
        let callShade = badgeColor(over: color("Call"))
        let raiseShade = badgeColor(over: color("Raise 1/3 pot · 4 BB"))
        assert(windowShade.blueComponent > windowShade.redComponent)
        assert(foldShade.blueComponent > foldShade.greenComponent && foldShade != windowShade)
        assert(callShade.greenComponent > callShade.redComponent)
        assert(raiseShade.redComponent > raiseShade.greenComponent)
        seat.show(nil)
        assert(seat.isHidden)
        let content=NSView(frame: NSRect(x: 0,y: 0,width: 1032,height: 130))
        let options=NSStackView(views: [NSButton(title: "Cancel",target: nil,action: nil),NSButton(title: "Stop now",target: nil,action: nil)])
        options.spacing=10; options.isHidden=true
        let scroll=ActionHistoryScrollView()
        let panel=NSStackView(); panel.orientation = .vertical; panel.alignment = .leading
        panel.edgeInsets=NSEdgeInsets(top: 7,left: 10,bottom: 7,right: 10)
        let navigation=NSStackView(views: [NSButton(title: "Preflop",target: nil,action: nil),NSButton(title: "Flop",target: nil,action: nil)])
        panel.addArrangedSubview(navigation); panel.addArrangedSubview(scroll)
        scroll.heightAnchor.constraint(equalToConstant: ActionHistoryStrip.height).isActive=true
        scroll.widthAnchor.constraint(equalTo: panel.widthAnchor,constant: -20).isActive=true
        panel.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive=true
        let spacer=NSView(); spacer.isHidden=true
        let toolbar=HistoryToolbar(views: [options,panel,spacer],history: panel,spacer: spacer)
        toolbar.translatesAutoresizingMaskIntoConstraints=false; content.addSubview(toolbar)
        NSLayoutConstraint.activate([toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor),toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor),toolbar.topAnchor.constraint(equalTo: content.topAnchor),toolbar.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        let actions=(0..<10).map { HandHistoryAction(street: "Preflop",board: [],seat: $0 % 2 == 0 ? "UTG+1" : "HJ",action: $0==0 ? "Raise to 2.5bb" : "Fold",amountBB: nil) }
        func layout(_ history: [HandHistoryAction]) {
            scroll.show(history); content.layoutSubtreeIfNeeded(); scroll.layoutSubtreeIfNeeded()
        }
        layout(actions)
        let width=scroll.contentSize.width
        assert(width>=1000,"History did not fill the empty toolbar: \(width)")
        for _ in 0..<40 {
            for view in navigation.arrangedSubviews { navigation.removeArrangedSubview(view); view.removeFromSuperview() }
            navigation.addArrangedSubview(NSButton(title: "Preflop",target: nil,action: nil))
            navigation.addArrangedSubview(NSButton(title: "Flop",target: nil,action: nil))
            layout(actions)
            assert(abs(scroll.contentSize.width-width)<0.1)
            assert(scroll.contentView.bounds.minX==0)
            assert(scroll.horizontalScroller?.isHidden != false,"Scroller visible despite fitting content")
        }
        content.setFrameSize(NSSize(width: 400,height: 130)); layout(actions)
        assert(scroll.strip.frame.width>scroll.contentSize.width)
        assert(scroll.horizontalScroller?.isHidden==false)
        scroll.contentView.scroll(to: NSPoint(x: 90,y: 0)); scroll.reflectScrolledClipView(scroll.contentView)
        layout(actions)
        assert(abs(scroll.contentView.bounds.minX-90)<0.1,"Unchanged rewind jumped to the end")
        layout(actions+[HandHistoryAction(street: "Flop",board: ["Js","Th","8c"],seat: "SB",action: "Check",amountBB: nil)])
        assert(abs(scroll.contentView.bounds.minX-(scroll.strip.frame.width-scroll.contentSize.width))<0.1)
        layout(actions)
        assert(scroll.contentView.bounds.minX==0,"Rewinding retained a stale offset")
        content.setFrameSize(NSSize(width: 1032,height: 130)); layout(actions)
        assert(scroll.contentView.bounds.minX==0 && scroll.horizontalScroller?.isHidden != false)
        options.isHidden=false; layout(actions)
        let remaining=scroll.contentSize.width
        assert(remaining>700 && remaining<1000,"Remaining \(remaining), controls \(options.frame.width), panel \(panel.frame.width), hidden \(options.isHidden)")
        options.isHidden=true; layout(actions)
        assert(abs(scroll.contentSize.width-width)<0.1)
        print("History layout passed: square seat rendering and surface colors, 40 repeated rewinds, flexible width, real overflow only, preserved offsets, rewind reset and window/control resizing.")
    }
}
