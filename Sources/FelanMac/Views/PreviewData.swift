import FelanCore
import SwiftUI

@MainActor private func sampleModel() -> AppModel {
  let model = AppModel()
  let now = Date.now
  let home = FileManager.default.homeDirectoryForCurrentUser.path
  let question = PendingQuestion(interactionID: "billing-question", text: "Keep the old webhook endpoint while clients migrate?",
                                 choices: ["Keep it for 30 days", "Remove it in this PR"])
  func session(_ id: String, _ title: String, _ folder: String, _ model: String, _ state: RunState,
               _ secondsAgo: TimeInterval, subagents: Int = 0, question: PendingQuestion? = nil) -> SessionSummary {
    SessionSummary(id: id, title: title, cwd: "\(home)/work/\(folder)", model: model, run: state,
                   lastActivity: now.addingTimeInterval(-secondsAgo), subagents: subagents, question: question)
  }

  model.daemon = .ready
  model.daemonInfo = DaemonInfo(daemonVersion: "0.10.0", clientVersion: "0.44.0")
  model.tools = ToolPaths(felan: "\(home)/.local/bin/felan", felanVersion: "0.44.0")
  model.sessions = [
    session("billing", "Billing webhook migration", "billing", "claude-opus-5-5", .waiting, 120, question: question),
    session("auth", "Fix token refresh race", "auth", "gpt-6.2-sol", .running, 240, subagents: 2),
    session("pg", "Upgrade the Postgres driver", "api", "claude-sonnet-5-5", .running, 660),
    session("checkout", "Flaky checkout test", "storefront", "gpt-6.2-sol", .idle, 720),
    session("notes", "December release notes", "docs", "claude-haiku-5-5", .idle, 3_600),
    session("rate", "Rate limit the export endpoint", "api", "gpt-6.2-sol", .idle, 18_000),
    session("a11y", "Keyboard focus in the date picker", "storefront", "claude-opus-5-5", .idle, 86_400),
    session("retries", "Retry failed webhooks with backoff", "billing", "gpt-6.2-sol", .idle, 172_800),
    session("runners", "Move CI to the new runners", "infra", "claude-sonnet-5-5", .idle, 259_200),
  ]
  model.subscriptions = [
    Subscription(provider: "anthropic", label: "Claude", windows: [
      UsageWindow(label: "5-hour", usedPercent: 34, resetAt: now.addingTimeInterval(7_800)),
      UsageWindow(label: "Weekly", usedPercent: 62, resetAt: now.addingTimeInterval(273_600)),
    ]),
    Subscription(provider: "codex", label: "Codex", windows: [
      UsageWindow(label: "5-hour", usedPercent: 9, resetAt: now.addingTimeInterval(13_260)),
      UsageWindow(label: "Weekly", usedPercent: 18, resetAt: now.addingTimeInterval(475_200)),
    ]),
  ]
  model.opener = .herdr
  model.installedOpeners = [.herdr, .wezterm, .terminal, .iterm, .custom]
  model.customCommand = "wezterm start --cwd {folder} -- {felan}"
  model.openAtLogin = true
  return model
}

#Preview("Sessions", traits: .sizeThatFitsLayout) {
  PanelRootView(model: sampleModel())
    .preferredColorScheme(.dark)
}

#Preview("First run", traits: .sizeThatFitsLayout) {
  let model = sampleModel()
  model.screen = .setup
  return PanelRootView(model: model)
}

#Preview("Settings") {
  let model = sampleModel()
  model.voice.provider = "ChatGPT plan"
  return SettingsView(model: model)
    .frame(height: 520)
}
