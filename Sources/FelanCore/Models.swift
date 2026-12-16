import Foundation

// Shared value types. The daemon, voice and opener modules produce these; the app and views consume them.

public enum RunState: String, Sendable, Codable, Equatable {
  case idle, running, waiting, cancelling, interrupted
}

public struct PendingQuestion: Sendable, Equatable, Codable {
  public var interactionID: String
  public var text: String
  public var choices: [String]

  public init(interactionID: String, text: String, choices: [String] = []) {
    self.interactionID = interactionID
    self.text = text
    self.choices = choices
  }
}

public struct SessionSummary: Sendable, Equatable, Identifiable, Codable {
  public var id: String
  public var title: String
  /// Absolute working directory of the session.
  public var cwd: String
  /// Model ID such as `claude-opus-5-5`, empty when the daemon reports none.
  public var model: String
  public var run: RunState
  public var lastActivity: Date
  /// Number of child sessions (subagents) that are currently running.
  public var subagents: Int
  /// The question a waiting session asks. Filled from the attach snapshot, nil otherwise.
  public var question: PendingQuestion?

  public init(id: String, title: String, cwd: String, model: String, run: RunState, lastActivity: Date,
              subagents: Int = 0, question: PendingQuestion? = nil) {
    self.id = id
    self.title = title
    self.cwd = cwd
    self.model = model
    self.run = run
    self.lastActivity = lastActivity
    self.subagents = subagents
    self.question = question
  }

  /// Last path component of `cwd`, shown as the session's place.
  public var folderName: String { (cwd as NSString).lastPathComponent }
}

public struct UsageWindow: Sendable, Equatable, Codable {
  /// Window label as the daemon reports it, such as `5-hour` or `Weekly`.
  public var label: String
  public var usedPercent: Double
  public var resetAt: Date?

  public init(label: String, usedPercent: Double, resetAt: Date?) {
    self.label = label
    self.usedPercent = usedPercent
    self.resetAt = resetAt
  }
}

public struct Subscription: Sendable, Equatable, Codable, Identifiable {
  /// `anthropic`, `codex`, `xai` or `openai`.
  public var provider: String
  /// Display name such as `Claude` or `Codex`.
  public var label: String
  public var windows: [UsageWindow]
  /// Error code from the daemon, such as `NO_CREDENTIALS`. Windows may still hold stale values.
  public var error: String?

  public var id: String { provider }

  public init(provider: String, label: String, windows: [UsageWindow], error: String? = nil) {
    self.provider = provider
    self.label = label
    self.windows = windows
    self.error = error
  }
}

public struct DaemonInfo: Sendable, Equatable {
  public var daemonVersion: String
  public var clientVersion: String

  public init(daemonVersion: String, clientVersion: String) {
    self.daemonVersion = daemonVersion
    self.clientVersion = clientVersion
  }
}

public enum DaemonPhase: Sendable, Equatable {
  case ready, starting, stopping, stopped
}

// MARK: - Voice

public enum VoicePhase: String, Sendable, Codable, Equatable {
  case off, connecting, listening, speaking
}

public enum VoiceMode: String, Sendable, Codable, Equatable {
  case idle, call
  case pushToTalk = "push-to-talk"
}

public enum VoiceUpdateDelivery: String, Sendable, Codable, Equatable, CaseIterable {
  case immediate
  case afterYouSpeak = "after-you-speak"
}

/// Settings the voice engine can change, with the options it offers.
public struct VoiceChoices: Sendable, Equatable, Decodable {
  public struct Model: Sendable, Equatable, Decodable, Identifiable {
    /// `<provider>/<id>`.
    public var model: String
    public var label: String
    public var available: Bool
    public var reason: String?
    public var voices: [String]
    public var defaultVoice: String?
    public var id: String { model }

    public init(model: String, label: String, available: Bool, reason: String? = nil, voices: [String], defaultVoice: String? = nil) {
      self.model = model
      self.label = label
      self.available = available
      self.reason = reason
      self.voices = voices
      self.defaultVoice = defaultVoice
    }
  }

  public struct Language: Sendable, Equatable, Decodable, Identifiable {
    public var id: String
    public var label: String

    public init(id: String, label: String) {
      self.id = id
      self.label = label
    }
  }

  public var models: [Model]
  public var languages: [Language]

  public init(models: [Model], languages: [Language]) {
    self.models = models
    self.languages = languages
  }
}

/// One settings change. A nil voice means the provider default; a nil language lets the model follow the speaker.
public enum VoiceSettingChange: Sendable, Equatable {
  case model(String)
  case voice(String?)
  case language(String?)
  case updates(VoiceUpdateDelivery)
}

public struct Caption: Sendable, Equatable, Codable, Identifiable {
  public enum Speaker: String, Sendable, Codable { case user, felan, action }
  public var id: String
  public var speaker: Speaker
  public var text: String
  public var final: Bool

  public init(id: String, speaker: Speaker, text: String, final: Bool) {
    self.id = id
    self.speaker = speaker
    self.text = text
    self.final = final
  }
}

public struct VoiceStatus: Sendable, Equatable {
  public var phase: VoicePhase
  public var mode: VoiceMode
  public var micMuted: Bool
  /// Session the engine talks to, if any.
  public var focus: String?
  public var captions: [Caption]
  /// Voice provider label from settings, such as `openai`.
  public var provider: String?
  /// Key name from settings, such as `right-option`.
  public var key: String?
  /// `<provider>/<id>` from settings.
  public var model: String?
  public var voice: String?
  /// Language code from settings; nil follows the speaker.
  public var language: String?
  public var updates: VoiceUpdateDelivery
  /// Nil when the engine predates settings changes or has not listed its models yet.
  public var choices: VoiceChoices?
  public var notice: String?
  public var error: String?

  public init(phase: VoicePhase = .off, mode: VoiceMode = .idle, micMuted: Bool = false, focus: String? = nil,
              captions: [Caption] = [], provider: String? = nil, key: String? = nil, model: String? = nil,
              voice: String? = nil, language: String? = nil, updates: VoiceUpdateDelivery = .immediate,
              choices: VoiceChoices? = nil, notice: String? = nil, error: String? = nil) {
    self.phase = phase
    self.mode = mode
    self.micMuted = micMuted
    self.focus = focus
    self.captions = captions
    self.provider = provider
    self.key = key
    self.model = model
    self.voice = voice
    self.language = language
    self.updates = updates
    self.choices = choices
    self.notice = notice
    self.error = error
  }

  public static let off = VoiceStatus()
}

public enum VoiceCommand: Sendable, Equatable {
  case callStart
  case callEnd
  case focus(session: String?)
  case window(focused: Bool)
  case setting(VoiceSettingChange)
}

// MARK: - Opening sessions

public enum OpenerKind: String, Sendable, Codable, CaseIterable {
  case herdr, wezterm, terminal, iterm, custom
}

public struct OpenRequest: Sendable, Equatable {
  /// Nil starts a new session.
  public var sessionID: String?
  public var folder: String

  public init(sessionID: String?, folder: String) {
    self.sessionID = sessionID
    self.folder = folder
  }
}

public enum OpenError: Error, Sendable, Equatable {
  /// `tool` names the program that failed, such as `herdr`.
  case commandFailed(tool: String, exitCode: Int32, output: String)
  case toolMissing(String)
  case invalidCustomCommand
}

/// Executables found through the user's login shell. Nil when not found.
public struct ToolPaths: Sendable, Equatable {
  public var felan: String?
  public var herdr: String?
  public var wezterm: String?
  /// Version reported by `felan --version`, if found.
  public var felanVersion: String?

  public init(felan: String? = nil, herdr: String? = nil, wezterm: String? = nil, felanVersion: String? = nil) {
    self.felan = felan
    self.herdr = herdr
    self.wezterm = wezterm
    self.felanVersion = felanVersion
  }
}
