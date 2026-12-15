import Foundation

public enum SessionPresentation {
  public static func ordered(_ sessions: [SessionSummary]) -> [SessionSummary] {
    sessions.sorted { lhs, rhs in
      let left = rank(lhs.run), right = rank(rhs.run)
      return left == right ? lhs.lastActivity > rhs.lastActivity : left < right
    }
  }

  public static func isOlder(_ session: SessionSummary, now: Date) -> Bool {
    (session.run == .idle || session.run == .interrupted)
      && now.timeIntervalSince(session.lastActivity) > 3 * 3_600
  }

  public static func searchQuery(_ query: String) -> String {
    query.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public static func results(_ sessions: [SessionSummary], query: String, showOlder: Bool, now: Date) -> [SessionSummary] {
    let query = searchQuery(query)
    return ordered(sessions.filter { session in
      if query.isEmpty { return showOlder || !isOlder(session, now: now) }
      let searchable = [session.title, session.folderName, session.question?.text ?? "", session.id].joined(separator: " ")
      return searchable.range(of: query, options: .caseInsensitive) != nil
    })
  }

  public static func headerSummary(_ sessions: [SessionSummary], daemon: DaemonPhase) -> String {
    switch daemon {
    case .stopped: return "Daemon stopped"
    case .starting: return "Starting the daemon"
    case .stopping: return "Stopping when the current runs finish"
    case .ready: break
    }
    let waiting = sessions.count(where: { $0.run == .waiting })
    let running = sessions.count(where: { $0.run == .running })
    var parts: [String] = []
    if waiting > 0 { parts.append("\(waiting) needs you") }
    if running > 0 { parts.append("\(running) running") }
    if parts.isEmpty { return sessions.isEmpty ? "Ready" : "Nothing running" }
    return parts.joined(separator: ", ")
  }

  public static func rowStatus(_ session: SessionSummary, now: Date) -> String {
    let elapsed = now.timeIntervalSince(session.lastActivity)
    switch session.run {
    case .waiting: return "Needs you"
    case .running: return "Running \(CompactDuration.format(elapsed))"
    default: return "\(CompactDuration.format(elapsed)) ago"
    }
  }

  public static func rowSubtitle(_ session: SessionSummary) -> String {
    if session.run == .waiting, let question = session.question, !question.text.isEmpty {
      return question.text
    }
    var parts = [session.folderName, session.model].filter { !$0.isEmpty }
    if session.subagents > 0 { parts.append("\(session.subagents) subagents") }
    return parts.joined(separator: " · ")
  }

  private static func rank(_ run: RunState) -> Int {
    switch run {
    case .waiting: 0
    case .running: 1
    default: 2
    }
  }
}

enum CompactDuration {
  static func format(_ interval: TimeInterval, units: Int = 1) -> String {
    let seconds = Int(max(0, interval.rounded(.down)))
    let scales = [(86_400, "d"), (3_600, "h"), (60, "m"), (1, "s")]
    guard let first = scales.firstIndex(where: { seconds >= $0.0 }) else { return "0s" }
    let (unit, suffix) = scales[first]
    let primary = "\(seconds / unit)\(suffix)"
    guard units > 1, unit > 60 else { return primary }
    let (nextUnit, nextSuffix) = scales[first + 1]
    let remainder = seconds % unit / nextUnit
    return remainder == 0 ? primary : "\(primary) \(remainder)\(nextSuffix)"
  }
}
