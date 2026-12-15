import AppKit
import SwiftUI

/// The Felan mark in a 224 × 234 box: a ring, a small orbit dot and a core.
/// Paths come from `design/mock/mock.js` (RING, ORBIT, CORE).
enum FelanMark {
  static let size = CGSize(width: 224, height: 234)

  static let ring: [Op] = [
    .m(99.6, 6.1), .c(91.9, 7.2, 80.5, 10.4, 72.8, 13.5), .c(66.8, 15.9, 51.4, 24.5, 50.6, 25.9),
    .c(50.3, 26.3, 51.9, 28.8, 54.1, 31.5), .c(59.7, 38.5, 62.5, 48.1, 61.6, 57.1), .l(61, 64), .l(67.2, 58.9),
    .c(80.3, 48.3, 95.4, 42.9, 112.5, 42.7), .c(124.4, 42.6, 132.1, 44.4, 143.5, 49.9),
    .c(181.3, 68.2, 195.1, 114.4, 173.8, 151.2), .c(166.3, 164.2, 152.9, 175.9, 139.1, 181.5),
    .c(98, 198.2, 50.8, 172.3, 42.4, 128.4), .c(39.8, 114.7, 41.2, 98.6, 46, 87.4), .c(47.1, 84.9, 48, 82.7, 48, 82.5),
    .c(48, 82.4, 45.2, 83.4, 41.8, 84.8), .c(34, 88.1, 22.1, 88.4, 15, 85.6), .c(12.5, 84.7, 9.9, 83.8, 9.1, 83.7),
    .c(5.5, 83.2, 2.3, 108.9, 3.9, 124.7), .c(12.3, 206.7, 105.5, 251.8, 173.4, 206.6),
    .c(206.3, 184.7, 225.2, 144.3, 221, 104.9), .c(216.2, 59.9, 188.7, 24, 148.7, 10.5),
    .c(134.2, 5.7, 114.7, 3.9, 99.6, 6.1), .z,
  ]
  static let orbit: [Op] = [
    .m(16.5, 30.4), .c(7.6, 34.5, 3, 41.9, 3, 51.7), .c(3.1, 69.8, 22.7, 80.7, 38, 71.2),
    .c(49.9, 63.8, 52.4, 46.8, 43.2, 35.8), .c(39.7, 31.7, 31.6, 28, 26, 28), .c(23.4, 28, 19.4, 29, 16.5, 30.4), .z,
  ]
  static let core: [Op] = [
    .m(104, 85.9), .c(95.7, 88.4, 88.4, 95.7, 85, 104.6), .c(77.8, 123.8, 92.1, 144.2, 112.9, 144.2),
    .c(144.1, 144.2, 153.2, 100.7, 124.7, 87.4), .c(119.3, 84.9, 109.6, 84.2, 104, 85.9), .z,
  ]

  enum Op {
    case m(CGFloat, CGFloat), l(CGFloat, CGFloat), c(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat), z
  }

  /// Builds a path from SVG ops, scaled into `rect` with SVG's top-left origin.
  static func path(_ ops: [Op], in rect: CGRect) -> Path {
    let sx = rect.width / size.width, sy = rect.height / size.height
    let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
    var path = Path()
    for op in ops {
      switch op {
      case let .m(x, y): path.move(to: p(x, y))
      case let .l(x, y): path.addLine(to: p(x, y))
      case let .c(x1, y1, x2, y2, x, y): path.addCurve(to: p(x, y), control1: p(x1, y1), control2: p(x2, y2))
      case .z: path.closeSubpath()
      }
    }
    return path
  }
}

/// The mark as a SwiftUI view. `attention` paints the orbit dot orange, as when a session needs you.
struct FelanMarkView: View {
  var height: CGFloat
  var attention = false

  var body: some View {
    Canvas { context, size in
      let rect = CGRect(origin: .zero, size: size)
      context.fill(FelanMark.path(FelanMark.ring, in: rect), with: .foreground)
      context.fill(FelanMark.path(FelanMark.core, in: rect), with: .foreground)
      context.fill(FelanMark.path(FelanMark.orbit, in: rect), with: attention ? .color(Color(red: 1, green: 159 / 255, blue: 10 / 255)) : .foreground)
    }
    .frame(width: height * FelanMark.size.width / FelanMark.size.height, height: height)
    .accessibilityHidden(true)
  }
}
