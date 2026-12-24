import AppKit
import CoreText
@testable import Sui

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

        let scroll = ActionHistoryScrollView(frame: NSRect(x: 0, y: 0, width: 1032, height: ActionHistoryStrip.height))
        let actions = (0..<10).map { HandHistoryAction(street: "Preflop", board: [], seat: $0 % 2 == 0 ? "UTG+1" : "HJ", action: $0 == 0 ? "Raise to 2.5bb" : "Fold", amountBB: nil) }
        func layout(_ history: [HandHistoryAction], width: CGFloat? = nil) {
            if let width { scroll.setFrameSize(NSSize(width: width, height: ActionHistoryStrip.height)) }
            scroll.show(history); scroll.layoutSubtreeIfNeeded()
        }
        var offset: CGFloat { scroll.contentView.bounds.minX }
        layout(actions)
        assert(offset == 0 && scroll.horizontalScroller?.isHidden != false, "Scroller visible despite fitting content")
        layout(actions, width: 400)
        assert(scroll.strip.frame.width > scroll.contentSize.width && scroll.horizontalScroller?.isHidden == false)
        scroll.contentView.scroll(to: NSPoint(x: 90, y: 0)); scroll.reflectScrolledClipView(scroll.contentView)
        layout(actions)
        assert(abs(offset - 90) < 0.1, "Unchanged history moved")
        layout(actions + [HandHistoryAction(street: "Flop", board: ["Js","Th","8c"], seat: "SB", action: "Check", amountBB: nil)])
        assert(abs(offset - (scroll.strip.frame.width - scroll.contentSize.width)) < 0.1, "New action is off screen")
        layout(actions)
        assert(offset == 0, "Rewinding kept the old offset")
        layout(actions, width: 1032)
        assert(offset == 0 && scroll.horizontalScroller?.isHidden != false)
        print("History layout passed: square seat rendering, surface colors, overflow, preserved offsets and rewind reset.")
    }
}
