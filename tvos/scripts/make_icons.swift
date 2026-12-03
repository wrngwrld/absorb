// Renders the Apple TV app icon layers and Top Shelf images from Absorb's
// icon artwork (assets/icon/app_icon_foreground.png).
//
// Usage (from the repo root):
//   swift tvos/scripts/make_icons.swift
import AppKit
import CoreGraphics
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let catalog = root.appendingPathComponent("tvos/Runner/Assets.xcassets/AppIcon.brandassets")
let foregroundURL = root.appendingPathComponent("assets/icon/app_icon_foreground.png")

guard let fgImage = NSImage(contentsOf: foregroundURL),
      let foreground = fgImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
  fatalError("cannot read \(foregroundURL.path)")
}

// The dark of the phone icon's background.
let background = CGColor(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x11 / 255.0, alpha: 1)
let glow = CGColor(red: 0x4D / 255.0, green: 0xB6 / 255.0, blue: 0xAC / 255.0, alpha: 0.18)

func render(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
  let ctx = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.interpolationQuality = .high
  draw(ctx)
  return ctx.makeImage()!
}

func write(_ image: CGImage, _ path: String) {
  let url = catalog.appendingPathComponent(path)
  let rep = NSBitmapImageRep(cgImage: image)
  try! rep.representation(using: .png, properties: [:])!.write(to: url)
  print("wrote \(path) \(image.width)x\(image.height)")
}

/// Solid background with a soft teal glow behind where the bars sit.
func drawBack(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat, glowCenter: CGPoint) {
  ctx.setFillColor(background)
  ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
  let gradient = CGGradient(
    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
    colors: [glow, CGColor(red: 0, green: 0, blue: 0, alpha: 0)] as CFArray,
    locations: [0, 1])!
  ctx.drawRadialGradient(
    gradient, startCenter: glowCenter, startRadius: 0, endCenter: glowCenter,
    endRadius: h * 0.75, options: [])
}

/// The bars artwork, scaled so the bars fill [barsHeight] of the canvas.
/// In the 1024px source the bars span about 55% of the height.
func drawBars(_ ctx: CGContext, center: CGPoint, barsHeight: CGFloat) {
  let side = barsHeight / 0.55
  ctx.draw(foreground, in: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
}

// App icon layers: 400x240 @1x/@2x, and 1280x768 for the App Store.
for (dir, w, h, suffix) in [
  ("App Icon.imagestack", 400, 240, ""),
  ("App Icon.imagestack", 800, 480, "@2x"),
  ("App Icon - App Store.imagestack", 1280, 768, ""),
] {
  let W = CGFloat(w), H = CGFloat(h)
  let center = CGPoint(x: W / 2, y: H / 2)
  write(render(w, h) { drawBack($0, W, H, glowCenter: center) },
        "\(dir)/Back.imagestacklayer/Content.imageset/Back\(suffix).png")
  write(render(w, h) { _ in },
        "\(dir)/Middle.imagestacklayer/Content.imageset/Middle\(suffix).png")
  write(render(w, h) { drawBars($0, center: center, barsHeight: H * 0.62) },
        "\(dir)/Front.imagestacklayer/Content.imageset/Front\(suffix).png")
}

// Top Shelf images (shown when the extension has nothing to list).
for (dir, file, w, h) in [
  ("Top Shelf Image.imageset", "top-shelf.png", 1920, 720),
  ("Top Shelf Image.imageset", "top-shelf@2x.png", 3840, 1440),
  ("Top Shelf Image Wide.imageset", "top-shelf-wide.png", 2320, 720),
  ("Top Shelf Image Wide.imageset", "top-shelf-wide@2x.png", 4640, 1440),
] {
  let W = CGFloat(w), H = CGFloat(h)
  let center = CGPoint(x: W / 2, y: H / 2)
  write(render(w, h) { ctx in
    drawBack(ctx, W, H, glowCenter: center)
    drawBars(ctx, center: center, barsHeight: H * 0.5)
  }, "\(dir)/\(file)")
}
