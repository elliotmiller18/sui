import AppKit
@testable import Sui

@main struct GridRenderingChecks {
    static func main() {
        assert(Thread.isMainThread)
        for size in [0.0,-1,Double.nan,Double.infinity,13,51] { assert(HandGridGeometry(width: size,height: 520)==nil) }
        let geometry=HandGridGeometry(width: 520,height: 520)!
        assert(geometry.handIndex(x: .nan,y: 0)==nil && geometry.handIndex(x: 520,y: 0)==nil)
        assert(geometry.handIndex(x: 0,y: 0)==0 && geometry.handIndex(x: 519,y: 519)==168)
        _ = NSApplication.shared
        let grid=Grid(frame: NSRect(x: 0,y: 0,width: 520,height: 520))
        let image=NSBitmapImageRep(bitmapDataPlanes: nil,pixelsWide: 1040,pixelsHigh: 1040,bitsPerSample: 8,samplesPerPixel: 4,hasAlpha: true,isPlanar: false,colorSpaceName: .deviceRGB,bytesPerRow: 0,bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep: image)
        let chart=Chart(source: "test",spot: Spot(id: "",position: "OOP",actions: []),note: "",actions: ["Raise","Fold"],frequencies: Dictionary(uniqueKeysWithValues: hands.map { ($0,[0.3,0.7]) }))
        grid.chart=chart; grid.workingEdges=rangeBorderSegments(for: ["AA","AKs","AKo","KK","A5s"])
        for i in 0..<300 {
            autoreleasepool {
                let sizes: [CGFloat]=[0,13,52,104,520,980]
                let size=sizes[i%sizes.count]
                grid.frame=NSRect(x: 0,y: 0,width: size,height: size)
                grid.isPreview=i%2==0; grid.pulse=Double(i%10)/10
                grid.draw(grid.bounds)
            }
        }
        grid.frame = NSRect(x: 0, y: 0, width: 520, height: 520)
        grid.isPreview = false
        grid.chart = Chart(source: "test", spot: chart.spot, note: "", actions: chart.actions,
                           frequencies: ["AKo": [0.4, 0.6]], rangeCoverage: ["AKo": 0.5])
        grid.draw(grid.bounds)
        func checkPixel(_ x: Int, _ expected: NSColor) {
            let ink = expected.usingColorSpace(.deviceRGB)!
            let pixel = image.colorAt(x: x, y: image.pixelsHigh - 1 - 45)!.usingColorSpace(.deviceRGB)!
            assert(abs(ink.redComponent - pixel.redComponent) < 0.02 &&
                   abs(ink.greenComponent - pixel.greenComponent) < 0.02 &&
                   abs(ink.blueComponent - pixel.blueComponent) < 0.02)
        }
        checkPixel(4, color("Raise"))
        checkPixel(12, color("Fold"))
        checkPixel(30, SuiStyle.elevated)
        grid.chart=Chart(source: "test",spot: chart.spot,note: "",actions: [],frequencies: [:])
        grid.draw(grid.bounds)
        print("Grid drawing passed: layouts, redraws, outlines, preview cells and partial postflop reach.")
    }
}
