// Draws the original app icon (a ring and a pulse line) into both asset catalogs.
import AppKit

let size = 1024
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(CGColor(srgbRed: 0.04, green: 0.06, blue: 0.11, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.setLineWidth(62)
ctx.setStrokeColor(CGColor(srgbRed: 0.16, green: 0.8, blue: 0.72, alpha: 1))
ctx.addArc(center: CGPoint(x: 512, y: 512), radius: 340, startAngle: .pi / 2, endAngle: .pi / 2 - 5.0, clockwise: true)
ctx.strokePath()
ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0.27, blue: 0.33, alpha: 1))
ctx.setLineWidth(48)
ctx.addLines(between: [(260, 512), (390, 512), (450, 650), (545, 340), (615, 575), (650, 512), (764, 512)].map { CGPoint(x: $0.0, y: $0.1) })
ctx.strokePath()
let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
for (folder, platform) in [("iOSApp", "ios"), ("WatchApp", "watchos")] {
    let dir = URL(fileURLWithPath: folder + "/Assets.xcassets/AppIcon.appiconset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try png.write(to: dir.appending(path: "icon.png"))
    try #"{"images":[{"filename":"icon.png","idiom":"universal","platform":"\#(platform)","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#
        .write(to: dir.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
    try #"{"info":{"author":"xcode","version":1}}"#.write(to: URL(fileURLWithPath: folder + "/Assets.xcassets/Contents.json"), atomically: true, encoding: .utf8)
}
