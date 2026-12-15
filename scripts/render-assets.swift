import AppKit
import CoreText
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let cursorURL = URL(fileURLWithPath: CommandLine.arguments[2])
let nyanURL = URL(fileURLWithPath: CommandLine.arguments[3])
let resources = root.appendingPathComponent("Sources/CursorFastProxy/Resources")
let acid = NSColor(srgbRed: 200 / 255, green: 255 / 255, blue: 0, alpha: 1)

func bitmap(from image: NSImage) -> NSBitmapImageRep {
    guard let rep = NSBitmapImageRep(data: image.tiffRepresentation!) else {
        fputs("нет пикселей\n", stderr)
        exit(1)
    }
    return rep
}

func luminance(_ color: NSColor) -> CGFloat {
    (color.redComponent + color.greenComponent + color.blueComponent) / 3
}

func deviceColor(_ color: NSColor) -> NSColor {
    color.usingColorSpace(.deviceRGB) ?? color
}

func renderIcon() {
    let source = bitmap(from: NSImage(contentsOf: cursorURL)!)
    let threshold: CGFloat = 0.20
    let wide = source.pixelsWide
    let high = source.pixelsHigh
    var colors = Array(repeating: Array(repeating: NSColor?.none, count: wide), count: high)
    var bright = Array(repeating: Array(repeating: false, count: wide), count: high)
    var seed = (0, 0)
    var seedL: CGFloat = 0
    for y in 0..<high {
        for x in 0..<wide {
            guard let raw = source.colorAt(x: x, y: y) else { continue }
            let color = deviceColor(raw)
            colors[y][x] = color
            let level = luminance(color)
            bright[y][x] = level >= threshold
            if level > seedL {
                seedL = level
                seed = (x, y)
            }
        }
    }
    var seen = Array(repeating: Array(repeating: false, count: wide), count: high)
    var best: [(Int, Int)] = []
    var stack = [seed]
    seen[seed.1][seed.0] = true
    while let (cx, cy) = stack.popLast() {
        guard bright[cy][cx] else { continue }
        best.append((cx, cy))
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let nx = cx + dx
                let ny = cy + dy
                guard nx >= 0, ny >= 0, nx < wide, ny < high else { continue }
                guard bright[ny][nx], !seen[ny][nx] else { continue }
                seen[ny][nx] = true
                stack.append((nx, ny))
            }
        }
    }
    var minX = wide
    var minY = high
    var maxX = 0
    var maxY = 0
    var kept: [(Int, Int, NSColor)] = []
    for (x, y) in best {
        guard let color = colors[y][x] else { continue }
        kept.append((x, y, color))
        minX = min(minX, x)
        minY = min(minY, y)
        maxX = max(maxX, x)
        maxY = max(maxY, y)
    }
    let cropW = maxX - minX + 1
    let cropH = maxY - minY + 1
    let cube = NSImage(size: NSSize(width: cropW, height: cropH))
    cube.lockFocus()
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: cropW, height: cropH).fill()
    for (x, y, color) in kept {
        color.setFill()
        NSRect(x: x - minX, y: cropH - 1 - (y - minY), width: 1, height: 1).fill()
    }
    cube.unlockFocus()

    let canvas = NSImage(size: NSSize(width: 1024, height: 1024))
    canvas.lockFocus()
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()
    let margin: CGFloat = 118
    let plate = NSRect(x: margin, y: margin, width: 1024 - margin * 2, height: 1024 - margin * 2)
    let platePath = NSBezierPath(roundedRect: plate, xRadius: plate.width * 0.223, yRadius: plate.height * 0.223)
    acid.setFill()
    platePath.fill()
    NSGraphicsContext.current?.imageInterpolation = .none
    let side = 470.0
    let scale = min(side / CGFloat(cropW), side / CGFloat(cropH))
    let drawn = NSSize(width: CGFloat(cropW) * scale, height: CGFloat(cropH) * scale)
    cube.draw(in: NSRect(
        x: (1024 - drawn.width) / 2,
        y: plate.maxY - 78 - drawn.height,
        width: drawn.width,
        height: drawn.height
    ))
    let font = NSFont(name: "Press Start 2P", size: 54) ?? NSFont.monospacedSystemFont(ofSize: 54, weight: .bold)
    let text = "vps-proxy" as NSString
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.black,
        .paragraphStyle: style,
    ]
    text.draw(in: NSRect(x: plate.minX + 24, y: plate.minY + 46, width: plate.width - 48, height: 78), withAttributes: attributes)
    canvas.unlockFocus()

    let master = NSBitmapImageRep(data: canvas.tiffRepresentation!)!
    let iconset = root.appendingPathComponent("dist/AppIcon.iconset")
    try? FileManager.default.removeItem(at: iconset)
    try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    let sizes = [16, 32, 64, 128, 256, 512, 1024]
    let names = [
        16: ["icon_16x16.png"],
        32: ["icon_16x16@2x.png", "icon_32x32.png"],
        64: ["icon_32x32@2x.png"],
        128: ["icon_128x128.png"],
        256: ["icon_128x128@2x.png", "icon_256x256.png"],
        512: ["icon_256x256@2x.png", "icon_512x512.png"],
        1024: ["icon_512x512@2x.png"],
    ]
    for size in sizes {
        let scaled = NSImage(size: NSSize(width: size, height: size))
        scaled.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .none
        canvas.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        scaled.unlockFocus()
        let rep = NSBitmapImageRep(data: scaled.tiffRepresentation!)!
        let data = rep.representation(using: .png, properties: [:])!
        for name in names[size] ?? [] {
            try! data.write(to: iconset.appendingPathComponent(name))
        }
    }
    let png = master.representation(using: .png, properties: [:])!
    try! png.write(to: resources.appendingPathComponent("AppIcon.png"))
    let icns = resources.appendingPathComponent("AppIcon.icns")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
    try! process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 { exit(process.terminationStatus) }
    try? FileManager.default.removeItem(at: iconset)
}

func isSky(_ color: NSColor) -> Bool {
    color.blueComponent > 0.25 && color.redComponent < 0.30 && color.greenComponent < 0.50
        && color.blueComponent > color.redComponent
}

func renderNyan() {
    let source = bitmap(from: NSImage(contentsOf: nyanURL)!)
    let width = source.pixelsWide
    let height = source.pixelsHigh
    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ), let data = ctx.data else { exit(1) }
    let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
    var minX = width
    var minY = height
    var maxX = 0
    var maxY = 0
    for y in 0..<height {
        for x in 0..<width {
            let color = deviceColor(source.colorAt(x: x, y: y) ?? .black)
            let camera = x < 110 && y > 430
            let edge = x < 6 || y < 6 || x > width - 6 || y > height - 6
            let drop = isSky(color) || camera || (edge && luminance(color) < 0.4)
            let index = (y * width + x) * 4
            if drop {
                pixels[index] = 0
                pixels[index + 1] = 0
                pixels[index + 2] = 0
                pixels[index + 3] = 0
            } else {
                pixels[index] = UInt8(color.redComponent * 255)
                pixels[index + 1] = UInt8(color.greenComponent * 255)
                pixels[index + 2] = UInt8(color.blueComponent * 255)
                pixels[index + 3] = 255
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
    }
    guard let full = ctx.makeImage() else { exit(1) }
    let crop = CGRect(x: minX, y: height - maxY - 1, width: maxX - minX + 1, height: maxY - minY + 1)
    guard let cropped = full.cropping(to: crop) else { exit(1) }
    let rep = NSBitmapImageRep(cgImage: cropped)
    try! rep.representation(using: .png, properties: [:])!.write(to: resources.appendingPathComponent("nyan.png"))
}

let fontURL = resources.appendingPathComponent("Fonts/PressStart2P-Regular.ttf")
CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
renderIcon()
renderNyan()
print("assets ok")
