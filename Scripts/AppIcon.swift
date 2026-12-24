import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        guard
            let image = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0),
            let gc = NSGraphicsContext(bitmapImageRep: image)
        else { fatalError("Cannot create app icon") }
        NSGraphicsContext.current = gc
        let c = gc.cgContext
        c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        c.addPath(
            CGPath(
                roundedRect: CGRect(x: 82, y: 82, width: 860, height: 860), cornerWidth: 194, cornerHeight: 194,
                transform: nil))
        c.clip()
        let colors = [
            NSColor(srgbRed: 0.23, green: 0.19, blue: 0.37, alpha: 1).cgColor,
            NSColor(srgbRed: 0.07, green: 0.06, blue: 0.11, alpha: 1).cgColor,
        ]
        let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
        c.drawLinearGradient(
            gradient, start: CGPoint(x: 115, y: 870), end: CGPoint(x: 853, y: 98),
            options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        c.translateBy(x: 512, y: 512)
        c.rotate(by: -0.41)
        for i in -1...1 {
            let h: CGFloat = i == 0 ? 610 : 370
            c.setFillColor(
                (i == 0
                    ? NSColor(srgbRed: 0.87, green: 0.81, blue: 1, alpha: 1)
                    : NSColor(srgbRed: 0.64, green: 0.49, blue: 1, alpha: 1)).cgColor)
            c.addPath(
                CGPath(
                    roundedRect: CGRect(x: CGFloat(i) * 199 - 75, y: -h / 2, width: 150, height: h),
                    cornerWidth: 75, cornerHeight: 75, transform: nil))
            c.fillPath()
        }
        NSGraphicsContext.current = nil
        let suffix = scale == 2 ? "@2x" : ""
        try image.representation(using: .png, properties: [:])!.write(
            to: folder.appending(path: "icon_\(size)x\(size)\(suffix).png"))
    }
}
