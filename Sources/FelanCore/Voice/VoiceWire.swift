import Foundation

enum VoiceWire {
  static let maxFrame = 256 * 1024

  struct Reader {
    private var input: AsyncThrowingStream<Data, any Error>.Iterator
    private var chunk = Data()

    init(_ input: AsyncThrowingStream<Data, any Error>) {
      self.input = input.makeAsyncIterator()
    }

    mutating func next(isolation: isolated (any Actor)? = #isolation) async throws -> Data? {
      var frame = Data()
      while true {
        let newline = chunk.firstIndex(of: 10)
        let end = newline ?? chunk.endIndex
        guard frame.count + (end - chunk.startIndex) < VoiceWire.maxFrame else { throw VoiceWire.oversized }
        frame.append(contentsOf: chunk[..<end])
        if let newline {
          chunk = chunk[chunk.index(after: newline)...]
          guard String(data: frame, encoding: .utf8) != nil, !frame.starts(with: [0xef, 0xbb, 0xbf]) else {
            throw VoiceError.protocolError("Voice control frames must be UTF-8 JSON.")
          }
          return frame
        }
        guard let next = try await input.next(isolation: isolation) else {
          guard frame.isEmpty else { throw VoiceError.protocolError("Incomplete voice control frame.") }
          return nil
        }
        chunk = next
      }
    }
  }

  private struct Hello: Codable {
    let type: String
    let `protocol`: Int
    let build: String?
  }

  private struct StatusFrame: Decodable {
    let type: String
    let status: Status
  }

  private struct Status: Decodable {
    struct Settings: Decodable {
      let provider: String
      let model: String
      let key: String
      let voice: String?
      let language: String?
      let updates: VoiceUpdateDelivery?
    }

    let phase: VoicePhase
    let mode: VoiceMode
    let micMuted: Bool
    let focus: String?
    let captions: [Caption]
    let settings: Settings?
    let choices: VoiceChoices?
    let notice: String?
    let error: String?

    var model: VoiceStatus {
      VoiceStatus(phase: phase, mode: mode, micMuted: micMuted, focus: focus, captions: captions,
                  provider: settings?.provider, key: settings?.key, model: settings.map { "\($0.provider)/\($0.model)" },
                  voice: settings?.voice, language: settings?.language, updates: settings?.updates ?? .immediate,
                  choices: choices, notice: notice, error: error)
    }
  }

  private struct Command: Encodable {
    let type: String
    var session: String?
    var focused: Bool?
    var settings: SettingsUpdate?
  }

  /// Encodes one field, with an explicit null to clear the voice or language.
  private struct SettingsUpdate: Encodable {
    let change: VoiceSettingChange

    private enum Key: String, CodingKey { case model, voice, language, updates }

    func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: Key.self)
      switch change {
      case let .model(model): try container.encode(model, forKey: .model)
      case let .voice(voice): try container.encode(voice, forKey: .voice)
      case let .language(language): try container.encode(language, forKey: .language)
      case let .updates(updates): try container.encode(updates, forKey: .updates)
      }
    }
  }

  private struct CommandFrame: Encodable {
    var type = "command"
    let command: Command
  }

  static func checkHello(_ data: Data) throws {
    guard let hello = try? JSONDecoder().decode(Hello.self, from: data), hello.type == "hello", hello.protocol == 1,
          (hello.build?.utf16.count ?? 0) <= 256 else {
      throw VoiceError.protocolError("Expected voice control hello (protocol 1).")
    }
  }

  static func status(_ data: Data) throws -> VoiceStatus {
    guard let frame = try? JSONDecoder().decode(StatusFrame.self, from: data), frame.type == "status" else {
      throw VoiceError.protocolError("Invalid voice control status.")
    }
    return frame.status.model
  }

  static func hello(version: String) throws -> Data {
    let build = "felan-mac/\(version)"
    guard build.utf16.count <= 256 else { throw VoiceError.protocolError("Voice client build exceeds 256 characters.") }
    return try encode(Hello(type: "hello", protocol: 1, build: build))
  }

  static func command(_ value: VoiceCommand) throws -> Data {
    let command: Command = switch value {
    case .callStart: Command(type: "call.start")
    case .callEnd: Command(type: "call.end")
    case let .focus(session): Command(type: "focus", session: session)
    case let .window(focused): Command(type: "window", focused: focused)
    case let .setting(change): Command(type: "settings", settings: SettingsUpdate(change: change))
    }
    return try encode(CommandFrame(command: command))
  }

  private static func encode(_ value: some Encodable) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    var frame = try encoder.encode(value)
    guard frame.count < maxFrame else { throw oversized }
    frame.append(10)
    return frame
  }

  private static let oversized = VoiceError.protocolError("Voice control frame exceeds 256 KiB.")
}
