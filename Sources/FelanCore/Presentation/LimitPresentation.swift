import Foundation

public struct LimitPresentation: Sendable, Equatable {
  public struct Detail: Sendable, Equatable {
    public let label: String
    public let usage: String
    public let reset: String?
  }

  public let label: String
  public let windowText: String?
  public let progress: Double?
  public let warns: Bool
  public let message: String?
  public let details: [Detail]

  public init(_ subscription: Subscription, now: Date) {
    let weekly = subscription.windows.first { $0.label.caseInsensitiveCompare("Weekly") == .orderedSame }
    let short = weekly.flatMap { weekly in
      subscription.windows.filter {
        $0.usedPercent >= 75 && $0.usedPercent > weekly.usedPercent && Self.isShortWindow($0.label)
      }.max { $0.usedPercent < $1.usedPercent }
    }
    let window = short ?? weekly ?? subscription.windows.max { $0.usedPercent < $1.usedPercent }

    label = subscription.label
    windowText = window.map { "\($0.label) \(Self.percent($0.usedPercent))" }
    progress = window.map { min(max($0.usedPercent / 100, 0), 1) }
    warns = short != nil && subscription.error == nil
    message = subscription.error == nil ? nil : "Sign in to see limits"
    details = subscription.windows.map { window in
      Detail(
        label: window.label,
        usage: "\(Self.percent(window.usedPercent)) used",
        reset: window.resetAt.map { "resets in \(CompactDuration.format($0.timeIntervalSince(now), units: 2))" }
      )
    }
  }

  private static func percent(_ value: Double) -> String {
    "\(Int(value.rounded()))%"
  }

  private static func isShortWindow(_ label: String) -> Bool {
    let label = label.lowercased()
    if label.hasSuffix("daily") || label.hasSuffix("hourly") { return true }
    guard let match = label.firstMatch(of: /(?:^|\s)([0-9]+)\s*-?\s*(h|hours?|d|days?)$/),
          let length = Double(match.1), length > 0 else { return false }
    return length < (match.2.hasPrefix("h") ? 168 : 7)
  }
}
