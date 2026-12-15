import Dispatch
import Foundation

public struct DaemonControl: DaemonControlling {
  public enum Failure: LocalizedError, Equatable {
    case felanMissing
    case commandFailed(action: String, exitCode: Int32, stderr: String)

    public var errorDescription: String? {
      switch self {
      case .felanMissing:
        "The felan executable was not found."
      case let .commandFailed(action, exitCode, stderr):
        stderr.isEmpty ? "felan daemon \(action) exited with code \(exitCode)." : stderr
      }
    }
  }

  private let felanPath: String?
  private let runtimeLog: URL
  private let agentLog: URL

  public init(felanPath: String? = nil) {
    let agentDirectory = ProcessInfo.processInfo.environment["FELAN_AGENT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
      ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".felan", directoryHint: .isDirectory)
    self.init(felanPath: felanPath, runtimeDirectory: URL(fileURLWithPath: DaemonClient.defaultSocketPath).deletingLastPathComponent(),
              agentDirectory: agentDirectory)
  }

  init(felanPath: String?, runtimeDirectory: URL, agentDirectory: URL) {
    self.felanPath = felanPath
    runtimeLog = runtimeDirectory.appending(path: "stdout.log")
    agentLog = agentDirectory.appending(path: "logs/felan.jsonl")
  }

  public func start() async throws { try await run("start") }
  public func stop() async throws { try await run("stop") }
  public func restart() async throws { try await run("restart") }

  public func logURL() -> URL? {
    // The production runtime is fixed; only the daemon's agent log follows FELAN_AGENT_DIR.
    [runtimeLog, agentLog].first { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
  }

  private func run(_ action: String) async throws {
    try Task.checkCancellation()
    guard let felanPath, !felanPath.isEmpty else { throw Failure.felanMissing }
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
      DispatchQueue.global(qos: .utility).async {
        continuation.resume(with: Result {
          let process = Process()
          let executable = URL(fileURLWithPath: felanPath)
          process.executableURL = executable
          process.arguments = ["daemon", action]
          var environment = ProcessInfo.processInfo.environment
          // A Finder launch may not put Node, installed alongside felan, on PATH.
          let binDirectories = [executable, executable.resolvingSymlinksInPath()].map { $0.deletingLastPathComponent().path }
          environment["PATH"] = (binDirectories + [environment["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
          process.environment = environment
          process.standardInput = FileHandle.nullDevice
          process.standardOutput = FileHandle.nullDevice
          let stderr = Pipe()
          process.standardError = stderr
          try process.run()
          let output = stderr.fileHandleForReading.readDataToEndOfFile()
          process.waitUntilExit()
          guard process.terminationStatus == 0 else {
            let message = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure.commandFailed(action: action, exitCode: process.terminationStatus, stderr: message)
          }
        })
      }
    }
  }
}
