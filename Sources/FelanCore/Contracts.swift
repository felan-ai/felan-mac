import Foundation

// Interfaces between the app and the Felan processes. Each module implements one of these.

public protocol DaemonService: Sendable {
  /// Connects and says hello. Throws `DaemonError.notRunning` when the socket is missing or refuses.
  func connect() async throws -> DaemonInfo
  /// Top-level sessions (no subagents), with `subagents` counted and `question` filled for waiting ones.
  func sessions() async throws -> [SessionSummary]
  func subscriptions() async throws -> [Subscription]
  func disconnect() async
}

public enum DaemonError: Error, Sendable, Equatable {
  case notRunning
  case rejected(code: String, message: String)
  case protocolError(String)
  case disconnected
}

/// Starts and stops the daemon through the `felan daemon` CLI.
public protocol DaemonControlling: Sendable {
  func start() async throws
  func stop() async throws
  func restart() async throws
  /// Path of the daemon log file, for Show logs.
  func logURL() -> URL?
}

public protocol VoiceService: Sendable {
  /// Starts `felan voice --background` if needed and connects to its control socket.
  func connect() async throws
  /// Every status frame from the engine. Finishes when the connection closes.
  func statuses() async -> AsyncStream<VoiceStatus>
  func send(_ command: VoiceCommand) async throws
  func disconnect() async
}

public enum VoiceError: Error, Sendable, Equatable {
  case felanMissing
  case engineUnavailable(String)
  case protocolError(String)
  case disconnected
}

public protocol SessionOpening: Sendable {
  func open(_ request: OpenRequest, with opener: OpenerKind, customCommand: String, tools: ToolPaths) async throws
  /// Openers whose tools are installed, in menu order.
  func installedOpeners(tools: ToolPaths) -> [OpenerKind]
  /// First-run pick: herdr when its server runs, else the terminal running a Felan session, else Terminal.
  func defaultOpener(tools: ToolPaths) async -> OpenerKind
}

public protocol ToolLocating: Sendable {
  /// Asks the login shell where `felan`, `herdr` and `wezterm` are.
  func locate() async -> ToolPaths
}
