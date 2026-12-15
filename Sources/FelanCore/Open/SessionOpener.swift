import AppKit
import Foundation

public struct SessionOpener: SessionOpening {
  private static let weztermBundle = "com.github.wez.wezterm"
  private static let terminalBundle = "com.apple.Terminal"
  private static let itermBundle = "com.googlecode.iterm2"
  private static let herdrHostBundles = [terminalBundle, "com.mitchellh.ghostty",
                                         "org.alacritty", "net.kovidgoyal.kitty"]
  private static let probeWait = CommandWait.exit(timeout: .seconds(3))
  private let runner: any CommandRunner
  private let applicationURL: @Sendable (String) -> URL?
  private let activateHost: @MainActor @Sendable (Int32) -> Bool

  public init() {
    self.init(runner: ProcessCommandRunner(),
              applicationURL: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) },
              activateHost: { pid in
                guard let application = NSRunningApplication(processIdentifier: pid),
                      application.bundleURL != nil, application.activationPolicy == .regular else { return false }
                return application.activate()
              })
  }

  init(runner: any CommandRunner, applicationURL: @escaping @Sendable (String) -> URL?,
       activateHost: @escaping @MainActor @Sendable (Int32) -> Bool = { _ in false }) {
    self.runner = runner
    self.applicationURL = applicationURL
    self.activateHost = activateHost
  }

  public func installedOpeners(tools: ToolPaths) -> [OpenerKind] {
    let hasWezTerm = weztermPath(tools) != nil
    let hasITerm = applicationURL(Self.itermBundle) != nil
    let hasHost = hasWezTerm || hasITerm || Self.herdrHostBundles.contains { applicationURL($0) != nil }
    var kinds: [OpenerKind] = []
    if tools.herdr != nil && hasHost { kinds.append(.herdr) }
    if hasWezTerm { kinds.append(.wezterm) }
    kinds.append(.terminal)
    if hasITerm { kinds.append(.iterm) }
    kinds.append(.custom)
    return kinds
  }

  public func defaultOpener(tools: ToolPaths) async -> OpenerKind {
    if let herdr = tools.herdr,
       let output = try? await run(herdr, ["status", "server", "--json"], tool: "herdr", wait: Self.probeWait),
       (try? JSONDecoder().decode(HerdrStatus.self, from: Data(output.utf8)))?.running == true {
      return .herdr
    }
    return await processTable()?.felanTerminal() ?? .terminal
  }

  public func open(_ request: OpenRequest, with opener: OpenerKind, customCommand: String, tools: ToolPaths) async throws {
    let felan = [tools.felan ?? "felan"] + (request.sessionID.map { ["--session", $0] } ?? [])
    let tool = switch opener {
    case .herdr, .wezterm: opener.rawValue
    case .terminal, .iterm: "osascript"
    case .custom: "custom command"
    }
    guard !([request.folder] + felan).contains(where: { $0.utf8.contains(0) }) else {
      throw OpenError.commandFailed(tool: tool, exitCode: 2, output: "A command argument contains a NUL byte.")
    }
    switch opener {
    case .herdr:
      guard let herdr = tools.herdr else { throw OpenError.toolMissing(tool) }
      try await openInHerdr(request, felan: felan, herdr: herdr)
    case .wezterm:
      guard let wezterm = weztermPath(tools) else { throw OpenError.toolMissing(tool) }
      // WezTerm can become the GUI process itself if there is no existing GUI to handle the request.
      try await run(wezterm, ["start", "--cwd", request.folder, "--"] + felan,
                    tool: tool, wait: .startup(grace: .seconds(2)))
    case .terminal, .iterm:
      if opener == .iterm, applicationURL(Self.itermBundle) == nil { throw OpenError.toolMissing("iterm") }
      let shell = "cd -- \(OpenCommandText.shellWord(request.folder)) && \(OpenCommandText.shellCommand(felan))"
      let text = OpenCommandText.appleScriptString(shell)
      let script = if opener == .terminal {
        """
        tell application id "\(Self.terminalBundle)"
          activate
          do script \(text)
        end tell
        """
      } else {
        """
        tell application id "\(Self.itermBundle)"
          activate
          set terminalWindow to (create window with default profile)
          tell current session of terminalWindow to write text \(text)
        end tell
        """
      }
      try await run("/usr/bin/osascript", ["-e", script], tool: tool)
    case .custom:
      let shell = try OpenCommandText.customCommand(customCommand, folder: request.folder, felan: felan)
      try await run("/bin/zsh", ["-lc", "cd -- \(OpenCommandText.shellWord(request.folder)) || exit $?\n\(shell)"], tool: tool)
    }
  }

  private func openInHerdr(_ request: OpenRequest, felan: [String], herdr: String) async throws {
    var existingPane: String?
    if let session = request.sessionID {
      let agents = try await run(herdr, ["agent", "list"], tool: "herdr", wait: Self.probeWait)
      existingPane = try Self.parseHerdr(HerdrAgents.self, output: agents).pane(for: session)
    }
    if let existingPane {
      try await run(herdr, ["agent", "focus", existingPane], tool: "herdr", wait: Self.probeWait)
    } else {
      let tab = try await run(herdr, ["tab", "create", "--cwd", request.folder, "--focus"],
                              tool: "herdr", wait: Self.probeWait)
      let pane = try Self.parseHerdr(HerdrTab.self, output: tab).result.rootPane.paneID
      try await run(herdr, ["pane", "run", pane, OpenCommandText.shellCommand(felan)], tool: "herdr", wait: Self.probeWait)
    }
    if let processes = await processTable() {
      for pid in processes.herdrHostPIDs() {
        if await activateHost(pid) { break }
      }
    }
  }

  private func weztermPath(_ tools: ToolPaths) -> String? {
    tools.wezterm ?? applicationURL(Self.weztermBundle)?.appending(path: "Contents/MacOS/wezterm").path
  }

  private func processTable() async -> OpenProcessTable? {
    guard let result = try? await runner.run("/bin/ps", arguments: OpenProcessTable.arguments, wait: Self.probeWait),
          result.exitCode == 0 else { return nil }
    return OpenProcessTable(result.stdout)
  }

  private static func parseHerdr<T: Decodable>(_ type: T.Type, output: String) throws -> T {
    do {
      return try JSONDecoder().decode(type, from: Data(output.utf8))
    } catch {
      throw OpenError.commandFailed(tool: "herdr", exitCode: 0, output: "Unexpected herdr response: \(error.localizedDescription)")
    }
  }

  @discardableResult
  private func run(_ executable: String, _ arguments: [String], tool: String,
                   wait: CommandWait = .exit(timeout: nil)) async throws -> String {
    let result: CommandResult
    do {
      result = try await runner.run(executable, arguments: arguments, wait: wait)
    } catch {
      let failure = error as NSError
      if (failure.domain == NSCocoaErrorDomain && failure.code == NSFileNoSuchFileError) ||
        (failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoSuchFileError) ||
        (failure.domain == NSPOSIXErrorDomain && failure.code == Int(ENOENT)) {
        throw OpenError.toolMissing(tool)
      }
      throw OpenError.commandFailed(tool: tool, exitCode: 1, output: error.localizedDescription)
    }
    guard result.exitCode == 0 else {
      throw OpenError.commandFailed(tool: tool, exitCode: result.exitCode, output: result.output)
    }
    return result.stdout
  }
}

private struct HerdrStatus: Decodable {
  var running: Bool
}

struct HerdrAgents: Decodable {
  struct Result: Decodable { var agents: [Agent] }

  struct Agent: Decodable {
    struct Session: Decodable {
      var agent: String
      var kind: String
      var value: String
    }

    var paneID: String
    var agent: String?
    var session: Session?
    var sessionID: String?

    enum CodingKeys: String, CodingKey {
      case paneID = "pane_id"
      case agent
      case session = "agent_session"
      case sessionID = "agent_session_id"
    }

    var felanSessionID: String? {
      if let session {
        return session.agent == "felan" && session.kind == "id" ? session.value : nil
      }
      return agent == "felan" ? sessionID : nil
    }
  }

  var result: Result

  func pane(for session: String) -> String? {
    result.agents.first { $0.felanSessionID == session && !$0.paneID.isEmpty }?.paneID
  }
}

private struct HerdrTab: Decodable {
  struct Result: Decodable {
    var rootPane: Pane

    enum CodingKeys: String, CodingKey { case rootPane = "root_pane" }
  }

  struct Pane: Decodable {
    var paneID: String

    enum CodingKeys: String, CodingKey { case paneID = "pane_id" }
  }

  var result: Result
}
