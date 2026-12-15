import Foundation

enum DaemonWire {
  static let version = 1

  static func requestID(now: Date = .now) -> String {
    let timestamp = UInt64(now.timeIntervalSince1970 * 1_000)
    var bytes = UUID().uuid
    bytes.0 = UInt8(truncatingIfNeeded: timestamp >> 40)
    bytes.1 = UInt8(truncatingIfNeeded: timestamp >> 32)
    bytes.2 = UInt8(truncatingIfNeeded: timestamp >> 24)
    bytes.3 = UInt8(truncatingIfNeeded: timestamp >> 16)
    bytes.4 = UInt8(truncatingIfNeeded: timestamp >> 8)
    bytes.5 = UInt8(truncatingIfNeeded: timestamp)
    bytes.6 = (bytes.6 & 0x0f) | 0x70
    return UUID(uuid: bytes).uuidString.lowercased()
  }

  struct Request<Params: Encodable>: Encodable {
    let v = version
    let id: String
    let op: String
    let session: String?
    let params: Params
  }

  struct Empty: Codable {}

  struct HelloParams: Encodable {
    struct Target: Encodable { let kind = "production" }
    let clientVersion: String
    let `protocol` = version
    let kind = "headless"
    let interactionKinds: [String] = []
    let target = Target()
  }

  struct Identity: Codable, Sendable {
    let namespaceId: String
    let instanceId: String
    let agentDir: String
    let rootSet: [String]
  }

  struct Hello: Decodable, Sendable {
    let daemonVersion: String
    let identity: Identity
  }

  struct ReplyHeader: Decodable {
    let re: String?
  }

  struct Response<Result: Decodable>: Decodable {
    struct Failure: Decodable {
      let code: String
      let message: String
    }

    let v: Int?
    let control: Int?
    let outcome: String
    let error: Failure?
    let result: Result?

    func value() throws -> Result {
      if control == 1, outcome == "mismatch" { throw DaemonError.protocolError("Daemon protocol mismatch.") }
      guard v == version, control == nil else { throw DaemonError.protocolError("Unexpected daemon protocol version.") }
      switch outcome {
      case "accepted":
        if let result { return result }
      case "rejected", "indeterminate":
        if let error { throw DaemonError.rejected(code: error.code, message: error.message) }
      default: break
      }
      throw DaemonError.protocolError("Invalid daemon response.")
    }
  }

  struct PageParams: Encodable {
    let limit: Int
    let cursor: String?
  }

  struct SessionPage: Decodable {
    let entries: [SessionEntry]
    let cursor: String?
  }

  struct SessionEntry: Decodable {
    struct Model: Decodable { let id: String }
    struct Run: Decodable { let state: RunState }

    let session: String
    let root: String
    let parent: String?
    let cwd: String
    let title: String?
    let preview: String?
    let model: Model?
    let lastActivity: UInt64
    let run: Run
    let revision: UInt64?

    func summary(subagents: Int, question: PendingQuestion?) -> SessionSummary {
      let displayTitle = [title, preview].compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      return SessionSummary(id: session, title: displayTitle ?? "Untitled session", cwd: cwd, model: model?.id ?? "",
                            run: run.state, lastActivity: Date(timeIntervalSince1970: Double(lastActivity) / 1_000),
                            subagents: subagents, question: question)
    }
  }

  struct AttachParams: Encodable { let expected: Identity }
  struct DetachParams: Encodable { let attachmentId: String }

  struct Attachment: Decodable {
    enum CodingKeys: String, CodingKey { case attachmentId, snapshot }

    let attachmentId: String
    let snapshot: Snapshot?

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      attachmentId = try container.decode(String.self, forKey: .attachmentId)
      snapshot = try? container.decode(Snapshot.self, forKey: .snapshot)
    }
  }

  struct Snapshot: Decodable {
    let revision: UInt64?
    let interactions: [Interaction]

    var pendingQuestion: PendingQuestion? {
      guard let pending = interactions.first(where: { $0.state == "waiting" || $0.state == "deferred" }),
            let text = pending.request.questionText else { return nil }
      return PendingQuestion(interactionID: pending.id, text: text,
                             choices: (pending.request.choices ?? pending.request.options ?? []).map(\.title))
    }
  }

  struct Interaction: Decodable {
    struct Content: Decodable {
      struct Choice: Decodable { let title: String }

      let kind: String
      let title: String?
      let summary: String?
      let message: String?
      let choices: [Choice]?
      let options: [Choice]?

      var questionText: String? {
        switch kind {
        case "tool_approval": summary
        case "dependency": message
        default: title
        }
      }
    }

    let id: String
    let state: String
    let request: Content
  }

  struct HostSubscriptions: Decodable {
    let subscriptions: [SubscriptionEntry]
  }

  struct SubscriptionEntry: Decodable {
    struct Failure: Decodable { let code: String }
    struct Window: Decodable {
      let label: String
      let usedPercent: Double
      let resetAt: String?

      var displayLabel: String {
        switch label.lowercased() {
        case "5h", "5-hour": "5-hour"
        case "week", "weekly": "Weekly"
        default: label
        }
      }
    }

    let provider: String
    let label: String
    let windows: [Window]
    let error: Failure?

    func subscription() -> Subscription {
      let names = ["anthropic": "Claude", "codex": "Codex", "openai": "OpenAI", "xai": "Grok"]
      let dateFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
      return Subscription(provider: provider, label: names[provider] ?? label, windows: windows.map { window in
        UsageWindow(label: window.displayLabel, usedPercent: window.usedPercent, resetAt: window.resetAt.flatMap { try? dateFormat.parse($0) })
      }, error: error?.code)
    }
  }
}
