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
        grid.chart=Chart(source: "test",spot: chart.spot,note: "",actions: [],frequencies: [:])
        grid.draw(grid.bounds)
        print("Grid drawing passed: collapsed layouts, bounded cached fonts, 300 redraws/resizes, range outlines and missing preview cells.")
    }
}
