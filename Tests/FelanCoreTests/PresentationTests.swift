import FelanCore
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func session(_ id: String, _ run: RunState, secondsAgo: TimeInterval = 0,
                     title: String = "", folder: String = "", model: String = "",
                     subagents: Int = 0, question: PendingQuestion? = nil) -> SessionSummary {
  SessionSummary(id: id, title: title, cwd: folder, model: model, run: run,
                 lastActivity: now.addingTimeInterval(-secondsAgo), subagents: subagents, question: question)
}

@Test func presentationOrdersByRunStateThenActivity() {
  let sessions = [session("idle", .idle), session("oldWait", .waiting, secondsAgo: 20),
                  session("oldRun", .running, secondsAgo: 30), session("newRun", .running, secondsAgo: 4),
                  session("newWait", .waiting, secondsAgo: 5), session("interrupted", .interrupted, secondsAgo: 15),
                  session("cancelling", .cancelling, secondsAgo: 2), session("tied", .idle, secondsAgo: 2)]
  let expected = ["newWait", "oldWait", "newRun", "oldRun", "idle", "cancelling", "tied", "interrupted"]
  #expect(SessionPresentation.ordered(sessions).map(\.id) == expected)
}

@Test func presentationHidesOnlyIdleAndInterruptedSessionsOlderThanThreeHours() {
  let sessions = [session("idle", .idle, secondsAgo: 10_801), session("interrupted", .interrupted, secondsAgo: 10_801),
                  session("boundary", .idle, secondsAgo: 10_800), session("waiting", .waiting, secondsAgo: 20_000),
                  session("running", .running, secondsAgo: 20_000), session("cancelling", .cancelling, secondsAgo: 20_000)]
  #expect(sessions.filter { SessionPresentation.isOlder($0, now: now) }.map(\.id) == ["idle", "interrupted"])
  #expect(SessionPresentation.results(sessions, query: " \n", showOlder: false, now: now).map(\.id)
          == ["waiting", "running", "boundary", "cancelling"])
  #expect(SessionPresentation.results(sessions, query: "", showOlder: true, now: now).count == sessions.count)
}

@Test func presentationSearchIncludesOlderSessionsAndAllSearchFields() {
  let question = PendingQuestion(interactionID: "question", text: "Keep the old webhook endpoint?")
  let sessions = [session("B-18", .waiting, title: "Billing migration", folder: "/Users/me/work/billing", question: question),
                  session("A-42", .idle, secondsAgo: 50_000, title: "Improve exports", folder: "/Users/me/work/Exports", model: "codex"),
                  session("A-43", .running, title: "Fix exports")]
  func results(_ query: String) -> [String] {
    SessionPresentation.results(sessions, query: query, showOlder: false, now: now).map(\.id)
  }
  #expect(results(" liNG MIgr ") == ["B-18"])
  #expect(results("exports") == ["A-43", "A-42"])
  #expect(results("OLD WEBHOOK") == ["B-18"])
  #expect(results("a-42") == ["A-42"])
  #expect(results("codex").isEmpty)
  #expect(results("/Users/me").isEmpty)
}

@Test func presentationSummaryUsesCountsAndDaemonPhase() {
  let waiting = session("waiting", .waiting)
  let running = session("running", .running)
  let sessions = [waiting, running, session("running2", .running), session("idle", .idle)]
  #expect(SessionPresentation.headerSummary(sessions, daemon: .ready) == "1 needs you, 2 running")
  #expect(SessionPresentation.headerSummary([waiting], daemon: .ready) == "1 needs you")
  #expect(SessionPresentation.headerSummary([running], daemon: .ready) == "1 running")
  #expect(SessionPresentation.headerSummary([sessions[3]], daemon: .ready) == "Nothing running")
  #expect(SessionPresentation.headerSummary([], daemon: .ready) == "Ready")
  #expect(SessionPresentation.headerSummary(sessions, daemon: .stopped) == "Daemon stopped")
  #expect(SessionPresentation.headerSummary(sessions, daemon: .starting) == "Starting the daemon")
  #expect(SessionPresentation.headerSummary(sessions, daemon: .stopping) == "Stopping when the current runs finish")
}

@Test func presentationRowStatusUsesCompactElapsedTime() {
  #expect(SessionPresentation.rowStatus(session("wait", .waiting), now: now) == "Needs you")
  #expect(SessionPresentation.rowStatus(session("run", .running, secondsAgo: 251), now: now) == "Running 4m")
  #expect(SessionPresentation.rowStatus(session("idle", .idle, secondsAgo: 12 * 60), now: now) == "12m ago")
  #expect(SessionPresentation.rowStatus(session("cancel", .cancelling, secondsAgo: 3_600), now: now) == "1h ago")
  #expect(SessionPresentation.rowStatus(session("interrupt", .interrupted, secondsAgo: 2 * 86_400), now: now) == "2d ago")
  #expect(SessionPresentation.rowStatus(session("idle", .idle, secondsAgo: 5.9), now: now) == "5s ago")
  #expect(SessionPresentation.rowStatus(session("future", .idle, secondsAgo: -3), now: now) == "0s ago")
}

@Test func presentationRowSubtitleUsesQuestionOrNonemptyMetadata() {
  let question = PendingQuestion(interactionID: "q", text: "Proceed?")
  #expect(SessionPresentation.rowSubtitle(session("wait", .waiting, folder: "/work/billing", question: question)) == "Proceed?")
  #expect(SessionPresentation.rowSubtitle(session("run", .running, folder: "/work/auth", model: "gpt-6.2-sol",
                                                  subagents: 2, question: question)) == "auth · gpt-6.2-sol · 2 subagents")
  #expect(SessionPresentation.rowSubtitle(session("wait", .waiting, model: "codex")) == "codex")
  #expect(SessionPresentation.rowSubtitle(session("none", .idle)).isEmpty)
}

private func limits(_ windows: [UsageWindow], error: String? = nil) -> LimitPresentation {
  LimitPresentation(Subscription(provider: "anthropic", label: "Claude", windows: windows, error: error), now: now)
}

private func window(_ label: String, _ usage: Double, resetsIn: TimeInterval? = nil) -> UsageWindow {
  UsageWindow(label: label, usedPercent: usage, resetAt: resetsIn.map(now.addingTimeInterval))
}

@Test func presentationLimitPromotesAHotterShortWindowAtTheThreshold() {
  let weekly = window("Weekly", 62)
  let highWeekly = window("Weekly", 85)
  let below = limits([window("5-hour", 74.9), weekly])
  #expect(below.windowText == "Weekly 62%")
  #expect(!below.warns)
  let threshold = limits([window("5-hour", 75), weekly])
  #expect(threshold.windowText == "5-hour 75%")
  #expect(threshold.progress == 0.75)
  #expect(threshold.warns)
  let tied = limits([window("5-hour", 85), highWeekly])
  #expect(tied.windowText == "Weekly 85%")
  #expect(!tied.warns)
  let several = limits([window("5-hour", 81), window("Daily", 90), weekly])
  #expect(several.windowText == "Daily 90%")
}

@Test func presentationLimitWithoutWeeklyUsesHighestWindow() {
  let tile = limits([window("5-hour", 81), window("Daily", 90)])
  #expect(tile.label == "Claude")
  #expect(tile.windowText == "Daily 90%")
  #expect(tile.progress == 0.90)
  #expect(!tile.warns)
  #expect(tile.message == nil)
}

@Test func presentationLimitDoesNotCountAnotherWeeklyWindowOrExtraCreditsAsShort() {
  let tile = limits([window("Extra [on] $1.23/$20.00", 100), window("GPT-5.6 Week", 99), window("7-day", 98),
                     window("GPT-5.6 3h", 81), window("Weekly", 62)])
  #expect(tile.windowText == "GPT-5.6 3h 81%")
  #expect(tile.warns)
}

@Test func presentationLimitDetailsFormatUsageAndResetTimes() {
  let halfDay = window("5-hour", 34.2, resetsIn: 2 * 3_600 + 10 * 60)
  let weekly = window("Weekly", 62, resetsIn: 3 * 86_400 + 4 * 3_600)
  let tile = limits([halfDay, weekly, window("Daily", 80)])
  #expect(tile.details.map(\.label) == ["5-hour", "Weekly", "Daily"])
  #expect(tile.details.map(\.usage) == ["34% used", "62% used", "80% used"])
  #expect(tile.details.map(\.reset) == ["resets in 2h 10m", "resets in 3d 4h", nil])
}

@Test func presentationLimitErrorsKeepStaleWindowsButRemoveWarning() {
  let missing = limits([], error: "NO_CREDENTIALS")
  #expect(missing.label == "Claude")
  #expect(missing.message == "Sign in to see limits")
  #expect(missing.windowText == nil && missing.progress == nil && missing.details.isEmpty)
  let windows = [window("5-hour", 81), window("Weekly", 62)]
  let stale = limits(windows, error: "FETCH_FAILED")
  #expect(stale.message == "Sign in to see limits")
  #expect(stale.windowText == "5-hour 81%")
  #expect(stale.details == limits(windows).details)
  #expect(!stale.warns)
}
