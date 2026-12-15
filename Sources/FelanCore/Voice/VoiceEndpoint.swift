import CryptoKit
import Foundation

enum VoiceEndpoint {
  static let pathLimit = 103

  static func resolve(_ path: String, relativeTo cwd: String = FileManager.default.currentDirectoryPath) -> String {
    let bytes = path.utf8.first == 47 ? path.utf8 : (cwd + "/" + path).utf8
    var components: [String] = []
    for part in bytes.split(separator: 47) {
      switch String(decoding: part, as: UTF8.self) {
      case ".": break
      case "..": if !components.isEmpty { components.removeLast() }
      case let component: components.append(component)
      }
    }
    return "/" + components.joined(separator: "/")
  }

  static func path(agentDir: String, temporaryDirectory: String) throws -> String {
    let root = resolve(agentDir)
    guard !root.utf8.contains(0) else {
      throw VoiceError.engineUnavailable("Voice agent directory must not contain NUL.")
    }
    let primary = resolve(root + "/voice/control.sock")
    if primary.utf8.count <= pathLimit { return primary }

    let hash = SHA256.hash(data: Data(root.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    let fallback = resolve(temporaryDirectory + "/fv-\(hash)/c.sock")
    guard !fallback.utf8.contains(0), fallback.utf8.count <= pathLimit else {
      throw VoiceError.engineUnavailable("Voice control socket path is too long or invalid. Use a shorter TMPDIR.")
    }
    return fallback
  }
}
