#!/usr/bin/env swift
import AppKit

// Regenerate the legacy macOS AppIcon asset catalog from the unmasked artwork.
// Keep the 64pt inset and 200pt corner radius (1024pt canvas), matching the
// established macOS icon family. Alpha outside the rounded silhouette is
// essential on macOS versions that display the .icns raster without masking.
let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let artwork = project.appendingPathComponent("Design/AppIcon-source.png")
let catalog = project.appendingPathComponent("Quitty/Assets.xcassets/AppIcon.appiconset")
let source = NSImage(contentsOf: artwork)!
var sourceRect = CGRect(origin: .zero, size: source.size)
guard let image = source.cgImage(forProposedRect: &sourceRect, context: nil, hints: nil) else {
    fatalError("Cannot decode AppIcon-source.png")
}
precondition(image.width == image.height, "Expected square icon artwork")
let sizes: [(String, Int)] = [
    ("Mac-16.png", 16), ("Mac-16@2x.png", 32),
    ("Mac-32.png", 32), ("Mac-32@2x.png", 64),
    ("Mac-128.png", 128), ("Mac-128@2x.png", 256),
    ("Mac-256.png", 256), ("Mac-256@2x.png", 512),
    ("Mac-512.png", 512), ("App Store-512@2x.png", 1024),
]
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
for (name, size) in sizes {
    let context = CGContext(data: nil, width: size, height: size,
                            bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let inset = CGFloat(size) * 64 / 1024
    let radius = CGFloat(size) * 200 / 1024
    let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - 2 * inset, height: CGFloat(size) - 2 * inset)
    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.clip()
    context.draw(image, in: rect)
    let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: catalog.appendingPathComponent(name), options: .atomic)
    print("\(name): \(size) × \(size)")
}
