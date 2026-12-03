import AppKit
import ImageIO
import UniformTypeIdentifiers

// Run with an output directory to export just the macOS icon set.
let desktop = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let args = CommandLine.arguments.dropFirst()
guard args.count <= 1 else { fatalError("Usage: swift icon.swift [iconset-directory]") }
let catalog = args.first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? desktop.appendingPathComponent("macos/Runner/Assets.xcassets/AppIcon.appiconset")

func svg(_ path: String) -> NSImage {
    guard let image = NSImage(contentsOf: desktop.appendingPathComponent(path)) else {
        fatalError("Cannot load \(path)")
    }
    image.cacheMode = .never
    return image
}

let mark = svg("brand/mark.svg")
let badge = svg("web/favicon.svg")
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let celadon = CGColor(srgbRed: 168 / 255, green: 223 / 255, blue: 195 / 255, alpha: 1)

func render(_ size: Int, draw: (CGContext, CGRect) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    let graphics = NSGraphicsContext(cgContext: context, flipped: false)
    NSGraphicsContext.current = graphics
    graphics.imageInterpolation = .high
    draw(context, CGRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    return context.makeImage()!
}

func save(_ images: [CGImage], as format: UTType, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    guard let output = CGImageDestinationCreateWithURL(file as CFURL, format.identifier as CFString,
                                                       images.count, nil) else {
        fatalError("Cannot create \(file.path)")
    }
    for image in images { CGImageDestinationAddImage(output, image, nil) }
    guard CGImageDestinationFinalize(output) else { fatalError("Cannot write \(file.path)") }
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    let icon = render(size) { context, bounds in
        let inset = (bounds.width * 0.075).rounded()
        let tile = bounds.insetBy(dx: inset, dy: inset)
        if size <= 32 {
            badge.draw(in: tile)
        } else {
            let radius = tile.width * 7 / 32
            context.setFillColor(celadon)
            context.addPath(CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius,
                                   transform: nil))
            context.fillPath()
            mark.draw(in: tile)
        }
    }
    try save([icon], as: .png, to: catalog.appendingPathComponent("app_icon_\(size).png"))
}

if args.isEmpty {
    let brand = desktop.appendingPathComponent("brand", isDirectory: true)
    for name in ["mark", "lockup-zh", "lockup-en"] {
        let source = try String(contentsOf: brand.appendingPathComponent("\(name).svg"), encoding: .utf8)
        let ink = "fill=\"#13251F\""
        guard source.contains(ink) else { fatalError("Missing ink fill in \(name).svg") }
        let reversed = source.replacingOccurrences(of: ink, with: "fill=\"#A8DFC3\"")
        try reversed.write(to: brand.appendingPathComponent("\(name)-on-dark.svg"),
                           atomically: true, encoding: .utf8)
    }
    for (name, image, size) in [("cicada-mark", mark, 256), ("cicada-badge", badge, 112)] {
        let bitmap = render(size) { _, bounds in image.draw(in: bounds) }
        try save([bitmap], as: .png, to: desktop.appendingPathComponent("assets/brand/\(name).png"))
    }
    let frames = [16, 32, 48].map { size in render(size) { _, bounds in badge.draw(in: bounds) } }
    try save(frames, as: .ico, to: desktop.appendingPathComponent("web/favicon.ico"))
}
