import Foundation
import Testing
@testable import FelanCore

@Suite struct DaemonControlTests {
  @Test func invokesCLIWithDaemonActionsAndReturnsStderr() async throws {
    await #expect(throws: DaemonControl.Failure.felanMissing) { try await DaemonControl().start() }
    let directory = try temporaryDaemonDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let executable = directory.appending(path: "fake felan")
    try """
    #!/bin/sh
    [ "$#" -eq 2 ] && [ "$1" = daemon ] || exit 49
    printf '%s\\n' "$2" >> "${0%/*}/commands"
    if [ "$2" = restart ]; then
      printf 'Daemon refused to restart.\\n' >&2
      exit 42
    fi
    """.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    let control = DaemonControl(felanPath: executable.path)
    try await control.start()
    try await control.stop()
    await #expect(throws: DaemonControl.Failure.commandFailed(action: "restart", exitCode: 42, stderr: "Daemon refused to restart.")) {
      try await control.restart()
    }
    #expect(try String(contentsOf: directory.appending(path: "commands"), encoding: .utf8) == "start\nstop\nrestart\n")
  }

  @Test func locatesOperationalLogOrFallsBackToAgentLog() throws {
    let directory = try temporaryDaemonDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let runtime = directory.appending(path: "runtime")
    let agent = directory.appending(path: "configured-agent")
    let runtimeLog = runtime.appending(path: "stdout.log")
    let agentLog = agent.appending(path: "logs/felan.jsonl")
    let control = DaemonControl(felanPath: nil, runtimeDirectory: runtime, agentDirectory: agent)
    #expect(control.logURL() == nil)
    try FileManager.default.createDirectory(at: agentLog.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: agentLog)
    #expect(control.logURL() == agentLog)
    try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: false)
    try Data().write(to: runtimeLog)
    #expect(control.logURL() == runtimeLog)
  }

  private func temporaryDaemonDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: "FelanDaemonTests-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    return directory
  }
}
