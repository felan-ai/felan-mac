// Renders SF Symbols to PNGs for the mock: swift icons.swift <out-dir> <symbol>...
import AppKit

let args = Array(CommandLine.arguments.dropFirst())
guard let dir = args.first else {
  FileHandle.standardError.write(Data("usage: swift icons.swift <out-dir> <symbol>...\n".utf8))
  exit(2)
}
for name in args.dropFirst() {
  // build.py divides by this point size to turn pixels into em.
  guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 80, weight: .medium)) else {
    FileHandle.standardError.write(Data("No SF Symbol named \(name) on this macOS version\n".utf8))
    exit(1)
  }
  let width = Int(ceil(symbol.size.width)), height = Int(ceil(symbol.size.height))
  let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  symbol.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
  NSGraphicsContext.current?.flushGraphics()
  try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
}
