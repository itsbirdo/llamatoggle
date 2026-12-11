import AppKit

enum RenderError: Error {
    case cannotLoad(String)
    case cannotRender(String)
}

func load(_ name: String) throws -> NSImage {
    guard let image = NSImage(contentsOfFile: name) else {
        throw RenderError.cannotLoad(name)
    }
    return image
}

func render(_ layers: [NSImage], size: Int, to path: String) throws {
    let bounds = NSRect(x: 0, y: 0, width: size, height: size)
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw RenderError.cannotRender(path)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.clear(bounds)
    for layer in layers {
        layer.draw(in: bounds)
    }
    NSGraphicsContext.restoreGraphicsState()

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw RenderError.cannotRender(path)
    }
    try png.write(to: URL(fileURLWithPath: path))
}

let logo = try load("logo.svg")
try render([logo], size: 512, to: "logo.png")
for size in [16, 32, 128, 256, 512] {
    try render([logo], size: size, to: "AppIcon.iconset/icon_\(size)x\(size).png")
    try render([logo], size: 2 * size, to: "AppIcon.iconset/icon_\(size)x\(size)@2x.png")
}
