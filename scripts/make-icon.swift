// Draws the app icon from the mark in Sources/FelanMac/Shared/FelanMark.swift. Run scripts/make-icon.sh.
import AppKit
import SwiftUI

@main
struct MakeIcon {
  // Colors of the app icon in the design mock (.appicon in design/mock/mock.css).
  static let paper = NSColor(srgbRed: 0xf7 / 255, green: 0xf3 / 255, blue: 0xec / 255, alpha: 1)
  static let ink = NSColor(srgbRed: 0x25 / 255, green: 0x5f / 255, blue: 0x44 / 255, alpha: 1)

  static func main() throws {
    guard CommandLine.arguments.count == 2 else {
      FileHandle.standardError.write(Data("usage: make-icon <out.iconset>\n".utf8))
      exit(2)
    }
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try png(pixels: points * scale).write(to: folder.appending(path: name))
      }
    }
  }

  static func png(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    // Lay out on Apple's 1024-point icon grid: an 824-point tile with a soft shadow.
    let unit = CGFloat(pixels) / 1024
    cg.scaleBy(x: unit, y: unit)
    cg.translateBy(x: 0, y: 1024)
    cg.scaleBy(x: 1, y: -1)

    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: tile).cgPath
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    cg.addPath(tilePath)
    cg.setFillColor(paper.cgColor)
    cg.fillPath()
    cg.restoreGState()

    let height: CGFloat = 540
    let width = height * FelanMark.size.width / FelanMark.size.height
    let mark = CGRect(x: tile.midX - width / 2, y: tile.midY - height / 2, width: width, height: height)
    cg.setFillColor(ink.cgColor)
    for ops in [FelanMark.ring, FelanMark.orbit, FelanMark.core] {
      cg.addPath(FelanMark.path(ops, in: mark).cgPath)
      cg.fillPath()
    }

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
  }
}
