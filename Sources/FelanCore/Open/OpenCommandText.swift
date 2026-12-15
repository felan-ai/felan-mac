import Foundation

enum OpenCommandText {
  static func shellWord(_ word: String) -> String {
    // herdr and iTerm type into a PTY, where literal control characters can act as keystrokes.
    if word.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) {
      let escaped = word.unicodeScalars.map { scalar in
        switch scalar.value {
        case 0...31, 127: String(format: "\\%03o", scalar.value)
        case 39: "\\'"
        case 92: "\\\\"
        default: String(scalar)
        }
      }.joined()
      return "$'\(escaped)'"
    }
    return "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  static func shellCommand(_ arguments: [String]) -> String {
    arguments.map(shellWord).joined(separator: " ")
  }

  static func appleScriptString(_ text: String) -> String {
    let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
      .replacingOccurrences(of: "\r", with: "\\r")
      .replacingOccurrences(of: "\n", with: "\\n")
      .replacingOccurrences(of: "\t", with: "\\t")
    return "\"\(escaped)\""
  }

  static func customCommand(_ template: String, folder: String, felan: [String]) throws -> String {
    guard template.contains("{felan}") else { throw OpenError.invalidCustomCommand }
    return template.replacing(/\{folder\}|\{felan\}/) { match in
      match.output == "{folder}" ? shellWord(folder) : shellCommand(felan)
    }
  }
}
