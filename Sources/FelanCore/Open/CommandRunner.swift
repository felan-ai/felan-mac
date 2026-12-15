import Darwin
import Foundation

enum CommandWait: Sendable, Equatable {
  case exit(timeout: Duration?)
  case startup(grace: Duration)
}

struct CommandResult: Sendable, Equatable {
  var exitCode: Int32 = 0
  var stdout = ""
  var stderr = ""

  var output: String {
    [stdout, stderr].map { $0.trimmingCharacters(in: .newlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
  }
}

protocol CommandRunner: Sendable {
  func run(_ executable: String, arguments: [String], wait: CommandWait) async throws -> CommandResult
}

struct ProcessCommandRunner: CommandRunner {
  func run(_ executable: String, arguments: [String], wait: CommandWait) async throws -> CommandResult {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(with: Result { try Self.runProcess(executable, arguments: arguments, wait: wait) })
      }
    }
  }

  private static func runProcess(_ executable: String, arguments: [String], wait: CommandWait) throws -> CommandResult {
    guard !([executable] + arguments).contains(where: { $0.utf8.contains(0) }) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }

    // Files avoid waiting on a pipe that a child of the launched command may still hold open.
    let files = FileManager.default
    let directory = files.temporaryDirectory.appending(path: "felan-open-\(UUID().uuidString)")
    try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: directory) }
    let stdoutURL = directory.appending(path: "stdout")
    let stderrURL = directory.appending(path: "stderr")
    try Data().write(to: stdoutURL)
    try Data().write(to: stderrURL)
    let stdout = try FileHandle(forWritingTo: stdoutURL)
    defer { try? stdout.close() }
    let stderr = try FileHandle(forWritingTo: stderrURL)
    defer { try? stderr.close() }

    let finished = DispatchSemaphore(value: 0)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = stdout
    process.standardError = stderr
    process.terminationHandler = { _ in finished.signal() }
    try process.run()

    let timeout: Duration?
    switch wait {
    case .exit(let limit): timeout = limit
    case .startup(let grace): timeout = grace
    }
    if let timeout {
      let parts = timeout.components
      let interval = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
      if finished.wait(timeout: .now() + interval) == .timedOut, process.isRunning {
        if case .startup = wait { return CommandResult() }
        process.terminate()
        if finished.wait(timeout: .now() + .milliseconds(250)) == .timedOut, process.isRunning {
          _ = kill(process.processIdentifier, SIGKILL)
        }
        process.waitUntilExit()
        return CommandResult(exitCode: 124, stdout: try readOutput(stdoutURL),
                             stderr: try readOutput(stderrURL) + "\nCommand timed out.")
      }
    } else {
      finished.wait()
    }

    let offset: Int32 = process.terminationReason == .uncaughtSignal ? 128 : 0
    return CommandResult(exitCode: process.terminationStatus + offset,
                         stdout: try readOutput(stdoutURL), stderr: try readOutput(stderrURL))
  }

  private static func readOutput(_ url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    return String(decoding: try handle.read(upToCount: 1_048_576) ?? Data(), as: UTF8.self)
  }
}
