import Testing
@testable import FelanCore

@Test func folderNameIsLastPathComponent() {
  let s = SessionSummary(id: "a", title: "t", cwd: "/Users/me/work/auth", model: "m", run: .idle, lastActivity: .now)
  #expect(s.folderName == "auth")
}
