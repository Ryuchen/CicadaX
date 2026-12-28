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
let app = svg("../docs/brand/cicadax-mark.svg")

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

// ICO permits embedded PNG frames. A zero width/height byte denotes 256 px.
func ico(_ sizes: [Int]) -> Data {
    var header = Data([0, 0, 1, 0, UInt8(sizes.count), 0])
    var payload = Data()
    for size in sizes {
        let image = render(size) { _, bounds in (size < 32 ? badge : app).draw(in: bounds) }
        let frame = NSMutableData()
        let destination = CGImageDestinationCreateWithData(frame, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
        let side = UInt8(truncatingIfNeeded: size)
        header.append(contentsOf: [side, side, 0, 0, 1, 0, 32, 0])
        for value in [frame.length, 6 + 16 * sizes.count + payload.count] {
            withUnsafeBytes(of: UInt32(value).littleEndian) { header.append(contentsOf: $0) }
        }
        payload.append(frame as Data)
    }
    return header + payload
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    let icon = render(size) { _, bounds in (size < 32 ? badge : app).draw(in: bounds) }
    try save([icon], as: .png, to: catalog.appendingPathComponent("app_icon_\(size).png"))
}

if args.isEmpty {
    for (name, image, size) in [("cicada-mark", mark, 256), ("cicada-badge", badge, 112),
                                ("cicada-app", app, 256)] {
        let bitmap = render(size) { _, bounds in image.draw(in: bounds) }
        try save([bitmap], as: .png, to: desktop.appendingPathComponent("assets/brand/\(name).png"))
    }
    try ico([16, 24, 32, 48, 64, 128, 256]).write(
        to: desktop.appendingPathComponent("windows/runner/resources/app_icon.ico"), options: .atomic)
    let frames = [16, 32, 48].map { size in render(size) { _, bounds in badge.draw(in: bounds) } }
    try save(frames, as: .ico, to: desktop.appendingPathComponent("web/favicon.ico"))
}
