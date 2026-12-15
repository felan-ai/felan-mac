import AppKit
import FelanCore

struct StatusItemState: Equatable {
  private enum Icon: Equatable {
    case mark, dimmed, attention(String), voice
  }

  private let icon: Icon
  let label: String

  /// `problem` describes something the panel shows that needs the user, such as a session that failed to open.
  init(daemon: DaemonPhase, sessions: [SessionSummary], voice: VoiceStatus, problem: String? = nil) {
    let voiceLabel: String? = switch voice.phase {
    case .connecting: "Connecting"
    case .speaking: "Speaking"
    case .listening: voice.micMuted ? "Muted" : "Listening"
    case .off: nil
    }
    if let voiceLabel {
      icon = .voice
      label = "Felan, \(voiceLabel)"
      return
    }

    if let problem {
      icon = .attention("!")
      label = "Felan, \(problem)"
      return
    }

    switch daemon {
    case .stopped, .starting:
      icon = .dimmed
    case .ready, .stopping:
      let waiting = sessions.count(where: { $0.run == .waiting })
      icon = waiting > 0 ? .attention(String(waiting)) : .mark
    }
    label = "Felan, \(SessionPresentation.headerSummary(sessions, daemon: daemon))"
  }

  func image() -> NSImage {
    switch icon {
    case .mark: Self.templateMark(alpha: 1)
    case .dimmed: Self.templateMark(alpha: 0.42)
    case let .attention(title): Self.attentionMark(title: title)
    case .voice: Self.voicePill()
    }
  }

  private static func markWidth(height: CGFloat) -> CGFloat {
    height * FelanMark.size.width / FelanMark.size.height
  }

  private static func drawMark(in rect: CGRect, color: NSColor, orbitColor: NSColor? = nil) {
    for (ops, fill) in [(FelanMark.ring, color), (FelanMark.core, color), (FelanMark.orbit, orbitColor ?? color)] {
      fill.setFill()
      NSBezierPath(cgPath: FelanMark.path(ops, in: rect).cgPath).fill()
    }
  }

  private static func templateMark(alpha: CGFloat) -> NSImage {
    let size = NSSize(width: ceil(markWidth(height: 16)), height: 16)
    let image = NSImage(size: size, flipped: true) { @Sendable _ in
      let mark = NSRect(x: (size.width - markWidth(height: 16)) / 2, y: 0, width: markWidth(height: 16), height: 16)
      drawMark(in: mark, color: .black.withAlphaComponent(alpha))
      return true
    }
    image.isTemplate = true
    return image
  }

  // Each menu bar can have its own appearance, so colors resolve when AppKit draws the image for that
  // appearance. Setting a new image on appearance changes instead loops: the redraw for each display
  // changes the button's appearance again.
  private static func attentionMark(title: String) -> NSImage {
    let mark = NSRect(x: 0, y: 0, width: markWidth(height: 16), height: 16)
    let textSize = (title as NSString).size(withAttributes: [.font: attentionFont])
    let textX = ceil(mark.maxX) + 5
    return NSImage(size: NSSize(width: textX + ceil(textSize.width), height: 16), flipped: true) { @Sendable _ in
      let color = NSColor.labelColor
      let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      let orbitColor = NSColor(srgbRed: dark ? 1 : 217 / 255, green: dark ? 159 / 255 : 107 / 255,
                               blue: dark ? 10 / 255 : 0, alpha: 1)
      drawMark(in: mark, color: color, orbitColor: orbitColor)
      (title as NSString).draw(at: NSPoint(x: textX, y: (16 - textSize.height) / 2), withAttributes: [
        .font: attentionFont, .foregroundColor: color,
      ])
      return true
    }
  }

  private static var attentionFont: NSFont { .monospacedDigitSystemFont(ofSize: 13, weight: .semibold) }

  private static func voicePill() -> NSImage {
    NSImage(size: NSSize(width: 52, height: 24), flipped: true) { @Sendable rect in
      NSColor(srgbRed: 0.1836, green: 0.4964, blue: 0.3504, alpha: 1).setFill()
      NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
      drawMark(in: NSRect(x: 7, y: 4.5, width: markWidth(height: 15), height: 15), color: .white)

      NSColor.white.setFill()
      let heights: [CGFloat] = [5.4, 10.8, 7.2, 4.2]
      for (index, height) in heights.enumerated() {
        let bar = NSRect(x: 7 + markWidth(height: 15) + 5 + CGFloat(index) * 4.5,
                         y: (24 - height) / 2, width: 2.5, height: height)
        NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
      }
      return true
    }
  }
}
