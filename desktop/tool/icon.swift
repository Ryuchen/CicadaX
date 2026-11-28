import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Render the same paired wings as the reader's navigation mark.
let output = CommandLine.arguments[1]
for size in [16, 32, 64, 128, 256, 512, 1024] {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size)/40, y: CGFloat(size)/40)
    ctx.translateBy(x: 0, y: 40)
    ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(red: 0.067, green: 0.247, blue: 0.263, alpha: 1)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 1.8, y: 1.8, width: 36.4, height: 36.4), cornerWidth: 8, cornerHeight: 8, transform: nil))
    ctx.fillPath()
    ctx.translateBy(x: 4, y: 4)
    ctx.scaleBy(x: 0.8, y: 0.8)
    ctx.setStrokeColor(red: 0.76, green: 0.94, blue: 0.80, alpha: 1)
    ctx.setLineWidth(1.6)
    ctx.setLineJoin(.round)
    for mirror in [false, true] {
        ctx.saveGState()
        if mirror { ctx.translateBy(x: 40, y: 0);ctx.scaleBy(x: -1, y: 1) }
        ctx.move(to: CGPoint(x:19,y:13))
        ctx.addQuadCurve(to: CGPoint(x:3,y:5), control: CGPoint(x:12,y:5))
        ctx.addQuadCurve(to: CGPoint(x:16,y:28), control: CGPoint(x:3,y:22))
        ctx.closePath()
        ctx.strokePath()
        ctx.move(to: CGPoint(x:4,y:7));ctx.addLine(to: CGPoint(x:16,y:22));ctx.addLine(to: CGPoint(x:18,y:14));ctx.strokePath()
        ctx.restoreGState()
    }
    ctx.setLineWidth(2.5);ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x:20,y:11));ctx.addLine(to: CGPoint(x:20,y:32));ctx.strokePath()
    ctx.setFillColor(red: 0.76, green: 0.94, blue: 0.80, alpha: 1)
    ctx.fillEllipse(in: CGRect(x:17.7,y:8,width:4.6,height:4.6))
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath:"\(output)/app_icon_\(size).png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
}
