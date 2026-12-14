// Draws the Clover Terminal menu bar icon (a plain four-leaf clover, made to
// work as a template image: one colour, light or dark menu bar).
// Used by macos/build.sh: swift macos/assets/make-menu-icon.swift <out.png>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "menu-icon.png"
let size = 36

let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("no context")
}
ctx.setAllowsAntialiasing(true)
ctx.interpolationQuality = .high
ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))

ctx.translateBy(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
ctx.scaleBy(x: 1, y: -1)
ctx.scaleBy(x: CGFloat(size) / 1024 * 1.15, y: CGFloat(size) / 1024 * 1.15)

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

let leaf = leafPath()
for i in 0..<4 {
    ctx.saveGState()
    ctx.rotate(by: CGFloat(i) * .pi / 2)
    ctx.addPath(leaf)
    ctx.drawPath(using: .fill)
    ctx.restoreGState()
}

guard let image = ctx.makeImage() else { fatalError("no image") }
let url = URL(fileURLWithPath: out)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("no writer")
}
CGImageDestinationAddImage(dest, image, nil)
if !CGImageDestinationFinalize(dest) { fatalError("write failed") }
print("wrote \(out)")
