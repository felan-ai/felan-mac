import Darwin
import Foundation

struct OpenProcessTable {
  static let arguments = ["-xww", "-U", String(getuid()), "-o", "pid=,ppid=,command="]

  private struct Entry {
    var pid: Int32
    var ppid: Int32
    var command: Substring

    var words: [Substring] { command.split(whereSeparator: \.isWhitespace) }

    var appExecutable: Substring? {
      guard command.hasPrefix("/"), let bundle = command.range(of: ".app/Contents/MacOS/") else { return nil }
      return command[bundle.upperBound...].split(whereSeparator: \.isWhitespace).first
    }

    var name: Substring? { words.first?.split(separator: "/").last }

    var terminal: OpenerKind? {
      switch appExecutable ?? name {
      case "wezterm-gui", "WezTerm": .wezterm
      case "Terminal": .terminal
      case "iTerm2", "iTerm": .iterm
      default: nil
      }
    }

    var isFelanSession: Bool {
      let arguments = words
      let start: Int
      if name == "felan" {
        start = 1
      } else if name == "node", arguments.count > 1, arguments[1].split(separator: "/").last == "felan" {
        start = 2
      } else {
        return false
      }
      return arguments.dropFirst(start).first.map { $0 != "daemon" && $0 != "voice" } ?? true
    }

    var isHerdrClient: Bool {
      guard name == "herdr" else { return false }
      let arguments = words.dropFirst()
      switch arguments.first {
      case nil, "--handoff": return true
      case "--session": return arguments.count == 2 || arguments.dropFirst(2).first == "--handoff"
      case "session": return arguments.dropFirst().first == "attach"
      default: return false
      }
    }
  }

  private let processes: [Int32: Entry]

  init(_ output: String) {
    var entries: [Int32: Entry] = [:]
    for line in output.split(whereSeparator: \.isNewline) {
      let fields = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
      guard fields.count == 3, let pid = Int32(fields[0]), let ppid = Int32(fields[1]) else { continue }
      entries[pid] = Entry(pid: pid, ppid: ppid, command: fields[2])
    }
    processes = entries
  }

  func felanTerminal() -> OpenerKind? {
    for process in processes.values.sorted(by: { $0.pid < $1.pid }) where process.isFelanSession {
      if let terminal = ancestors(of: process).lazy.compactMap(\.terminal).first { return terminal }
    }
    return nil
  }

  func herdrHostPIDs() -> [Int32] {
    var found = Set<Int32>()
    return processes.values.sorted(by: { $0.pid < $1.pid }).flatMap { process -> [Int32] in
      guard process.isHerdrClient else { return [] }
      return ancestors(of: process).filter { $0.appExecutable != nil || $0.terminal != nil }.compactMap {
        found.insert($0.pid).inserted ? $0.pid : nil
      }
    }
  }

  private func ancestors(of process: Entry) -> [Entry] {
    var ancestors: [Entry] = []
    var visited = Set([process.pid])
    var pid = process.ppid
    while let parent = processes[pid], visited.insert(pid).inserted {
      ancestors.append(parent)
      pid = parent.ppid
    }
    return ancestors
  }
}
