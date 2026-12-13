// Draws the Clover Terminal app icon (an original four-leaf clover) as a PNG.
// Used by macos/build.sh: swift macos/assets/make-icon.swift <size> <out.png>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let size = CGFloat(Double(args.count > 1 ? args[1] : "1024") ?? 1024)
let out = args.count > 2 ? args[2] : "icon.png"

let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("no context")
}
ctx.setAllowsAntialiasing(true)
ctx.interpolationQuality = .high

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

// The icon's own grid: 1024 points, scaled to whatever size is asked for.
let s = size / 1024
ctx.scaleBy(x: s, y: s)
ctx.translateBy(x: 0, y: 1024)
ctx.scaleBy(x: 1, y: -1)

// Rounded background, lit from the top.
let bg = CGGradient(colorsSpace: space, colors: [rgb(0x14291c), rgb(0x07110b)] as CFArray, locations: [0, 1])!
let plate = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 228, cornerHeight: 228, transform: nil)
ctx.saveGState()
ctx.addPath(plate)
ctx.clip()
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 0), end: CGPoint(x: 512, y: 1024), options: [])
ctx.restoreGState()

/// One leaf: a heart with its point at the centre of the clover.
func leafPath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0, y: 24))
    p.addCurve(to: CGPoint(x: -206, y: 296), control1: CGPoint(x: -34, y: 150), control2: CGPoint(x: -206, y: 170))
    p.addCurve(to: CGPoint(x: -92, y: 376), control1: CGPoint(x: -206, y: 366), control2: CGPoint(x: -146, y: 404))
    p.addCurve(to: CGPoint(x: 0, y: 256), control1: CGPoint(x: -46, y: 352), control2: CGPoint(x: -12, y: 300))
    p.addCurve(to: CGPoint(x: 92, y: 376), control1: CGPoint(x: 12, y: 300), control2: CGPoint(x: 46, y: 352))
    p.addCurve(to: CGPoint(x: 206, y: 296), control1: CGPoint(x: 146, y: 404), control2: CGPoint(x: 206, y: 366))
    p.addCurve(to: CGPoint(x: 0, y: 24), control1: CGPoint(x: 206, y: 170), control2: CGPoint(x: 34, y: 150))
    p.closeSubpath()
    return p
}

let light = CGGradient(colorsSpace: space, colors: [rgb(0x9df2ae), rgb(0x33c266)] as CFArray, locations: [0, 1])!
let dark = CGGradient(colorsSpace: space, colors: [rgb(0x71e18e), rgb(0x1f9f52)] as CFArray, locations: [0, 1])!

ctx.saveGState()
ctx.translateBy(x: 512, y: 512)
let leaf = leafPath()
for i in 0..<4 {
    ctx.saveGState()
    ctx.rotate(by: CGFloat(i) * .pi / 2)
    ctx.addPath(leaf)
    ctx.clip()
    ctx.drawLinearGradient(i % 2 == 0 ? light : dark, start: CGPoint(x: -210, y: 400), end: CGPoint(x: 210, y: 20), options: [])
    ctx.restoreGState()
}
// The centre, where the four leaves meet.
ctx.setFillColor(rgb(0x0d1c13))
ctx.fillEllipse(in: CGRect(x: -34, y: -34, width: 68, height: 68))
ctx.restoreGState()

guard let image = ctx.makeImage() else { fatalError("no image") }
let url = URL(fileURLWithPath: out)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("no writer")
}
CGImageDestinationAddImage(dest, image, nil)
if !CGImageDestinationFinalize(dest) { fatalError("write failed") }
print("wrote \(out) at \(Int(size))px")
