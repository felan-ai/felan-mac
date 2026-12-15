import Foundation

public struct ShellToolLocator: ToolLocating {
  private static let names = ["felan", "herdr", "wezterm"]
  private static let timeout = CommandWait.exit(timeout: .seconds(3))
  private let runner: any CommandRunner
  private let shell: String
  private let directories: [String]
  private let isExecutable: @Sendable (String) -> Bool

  public init() {
    self.init(runner: ProcessCommandRunner(), shell: ProcessInfo.processInfo.environment["SHELL"],
              home: FileManager.default.homeDirectoryForCurrentUser.path,
              isExecutable: { path in
                var isDirectory: ObjCBool = false
                let files = FileManager.default
                return files.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue &&
                  files.isExecutableFile(atPath: path)
              })
  }

  init(runner: any CommandRunner, shell: String?, home: String, isExecutable: @escaping @Sendable (String) -> Bool) {
    self.runner = runner
    self.shell = shell.flatMap { $0.hasPrefix("/") ? $0 : nil } ?? "/bin/zsh"
    directories = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
    self.isExecutable = isExecutable
  }

  public func locate() async -> ToolPaths {
    let lookup = try? await runner.run(shell, arguments: ["-l", "-c", Self.lookupCommand], wait: Self.timeout)
    func path(for name: String) -> String? {
      if let lookup, let path = Self.loginPath(name, output: lookup.stdout), isExecutable(path) { return path }
      return directories.lazy.map { "\($0)/\(name)" }.first(where: isExecutable)
    }
    let felan = path(for: "felan")
    let herdr = path(for: "herdr")
    let wezterm = path(for: "wezterm")
    var version: String?
    if let felan {
      let result: CommandResult?
      if lookup?.exitCode == 0 {
        // A Felan script found through nvm may also need the login shell's PATH to find Node.
        result = try? await runner.run(shell, arguments: ["-l", "-c", "\(OpenCommandText.shellWord(felan)) --version"],
                                       wait: Self.timeout)
      } else {
        result = try? await runner.run(felan, arguments: ["--version"], wait: Self.timeout)
      }
      if let result, result.exitCode == 0 {
        version = result.stdout.split(whereSeparator: \.isNewline).last.map {
          $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if version?.isEmpty == true { version = nil }
      }
    }
    return ToolPaths(felan: felan, herdr: herdr, wezterm: wezterm, felanVersion: version)
  }

  static var lookupCommand: String {
    names.map { "printf '\\000\($0)\\000'; command -v \($0) || true;" }.joined(separator: " ") + " printf '\\000'"
  }

  static func loginPath(_ name: String, output: String) -> String? {
    guard let marker = output.range(of: "\0\(name)\0"), let end = output[marker.upperBound...].firstIndex(of: "\0") else {
      return nil
    }
    let value = output[marker.upperBound..<end]
    guard value.hasPrefix("/"), value.utf8.last == 10 else { return nil }
    return String(decoding: value.utf8.dropLast(), as: UTF8.self)
  }
}
