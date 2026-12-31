#!/usr/bin/env swift

import AppKit
import Foundation

// 从 1024 px 主图 assets/Covio.png 生成 Perch 应用图标的全部位图。
// 输出了 macOS 图标集、icns 和 Windows ICO；主图本身不在这里生成。

let root = URL(
    fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".",
    isDirectory: true
)
let master = root.appendingPathComponent("assets/Covio.png")
let iconset = root.appendingPathComponent("assets/Covio.iconset", isDirectory: true)
let icns = root.appendingPathComponent("macosApp/src/Covio.icns")
let windows = root.appendingPathComponent("assets/windows/Covio.ico")

guard let artwork = NSImage(contentsOf: master) else {
    FileHandle.standardError.write(Data("Cannot load icon master: \(master.path)\n".utf8))
    exit(1)
}

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.cgContext.interpolationQuality = .high
    artwork.draw(
        in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
        from: NSRect(origin: .zero, size: artwork.size),
        operation: .sourceOver,
        fraction: 1,
        respectFlipped: false,
        hints: [.interpolation: NSImageInterpolation.high]
    )
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func writeICO(_ sizes: [Int], to url: URL) throws {
    let images = sizes.map { (size: $0, data: render($0)) }
    var data = Data()
    func appendLE<T: FixedWidthInteger>(_ value: T, _ width: Int = MemoryLayout<T>.size) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { raw in
            data.append(contentsOf: raw.prefix(width))
        }
    }
    appendLE(UInt16(0), 2)
    appendLE(UInt16(1), 2)
    appendLE(UInt16(images.count), 2)
    var offset = 6 + 16 * images.count
    for image in images {
        data.append(UInt8(image.size == 256 ? 0 : image.size))
        data.append(UInt8(image.size == 256 ? 0 : image.size))
        data.append(0)
        data.append(0)
        appendLE(UInt16(1), 2)
        appendLE(UInt16(32), 2)
        appendLE(UInt32(image.data.count), 4)
        appendLE(UInt32(offset), 4)
        offset += image.data.count
    }
    for image in images { data.append(image.data) }
    try data.write(to: url, options: .atomic)
}

let sizes = [16, 32, 128, 256, 512]
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in sizes {
    try render(size).write(
        to: iconset.appendingPathComponent("icon_\(size)x\(size).png"), options: .atomic
    )
    try render(size * 2).write(
        to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"), options: .atomic
    )
}
try writeICO([16, 24, 32, 48, 64, 128, 256], to: windows)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["--convert", "icns", "--output", icns.path, iconset.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else { exit(process.terminationStatus) }

print("Wrote Perch app icon: \(iconset.path), \(icns.path), \(windows.path)")
