// Schreibt das App-Icon aus der Codex-Vorlage (design/appicon/tuete-01.png, randlos quadratisch)
// in allen Größen in das Asset. Aufruf im Projektordner: swift design/appicon/groessen.swift
import AppKit

let source = URL(fileURLWithPath: "design/appicon/tuete-01.png")
let assetFolder = URL(fileURLWithPath: "Einkaufszettel/Assets.xcassets/AppIcon.appiconset")

guard let data = try? Data(contentsOf: source), let bitmap = NSBitmapImageRep(data: data), let image = bitmap.cgImage else {
    fatalError("Vorlage fehlt: \(source.path)")
}

/// `macShape`: macOS-Icons bringen ihre abgerundete Form und den Rand selbst mit, iOS maskiert selbst.
func render(size: Int, macShape: Bool) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    context.interpolationQuality = .high
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    var frame = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    if macShape {
        frame = CGRect(x: 100, y: 100, width: 824, height: 824)
        context.addPath(CGPath(roundedRect: frame, cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.clip()
    }
    context.draw(image, in: frame)
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = [
    ["filename": "ios-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"],
]
try render(size: 1024, macShape: false).write(to: assetFolder.appendingPathComponent("ios-1024.png"))
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "mac-\(points)@\(scale)x.png"
        try render(size: points * scale, macShape: true).write(to: assetFolder.appendingPathComponent(name))
        images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: assetFolder.appendingPathComponent("Contents.json"))
print("App-Icon geschrieben: \(images.count) Dateien")
