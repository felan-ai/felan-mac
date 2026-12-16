import AppKit
import FelanCore
import Observation
import OSLog

enum PanelScreen: Equatable {
  case home, setup
}

enum VoiceProblem: Equatable {
  /// Microphone access is off in System Settings.
  case micBlocked
  /// The voice connection closed during a call.
  case dropped
}

struct OpenFailure: Equatable {
  var request: OpenRequest
  var title: String
  var tool: String
  var exitCode: Int32
}

/// What the shell does for the model. Implemented by the AppKit shell.
@MainActor
protocol AppPresenting: AnyObject {
  func hidePanel()
  func showSettings()
  /// Brings the terminal or app that now shows a session to the front.
  func activate(bundleIdentifier: String)
}

/// The app's state and actions. Views read it and call its methods; the shell presents it.
@MainActor
@Observable
final class AppModel {
  // Daemon
  var daemon: DaemonPhase = .stopped
  var daemonInfo: DaemonInfo?
  var sessions: [SessionSummary] = []
  var subscriptions: [Subscription] = []

  // Voice
  var voice: VoiceStatus = .off
  var voiceProblem: VoiceProblem?
  var micGranted = false
  var accessibilityGranted = false

  // Panel
  var panelOpen = false {
    didSet {
      if panelOpen { refreshPermissions() }
      updateVoiceFocus()
    }
  }
  var screen: PanelScreen = .home
  var query = "" {
    didSet { if query != oldValue { pick = 0 } }
  }
  /// Index of the highlighted search result.
  var pick = 0 {
    didSet { updateVoiceFocus() }
  }
  var showOlder = false
  /// Provider of the limit tile whose detail is open.
  var expandedLimit: String?
  var openFailure: OpenFailure?

  // Settings, persisted in UserDefaults.
  var opener: OpenerKind = .terminal
  var customCommand = ""
  var openAtLogin = false
  var notifyWhenWaiting = true

  // Environment
  var tools = ToolPaths()
  var installedOpeners: [OpenerKind] = [.terminal]
  let appVersion: String = AppModel.bundleVersion

  weak var presenter: AppPresenting?

  private static let bundleVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
  private static let logger = Logger(subsystem: "ai.felan.mac", category: "model")

  private enum Preference {
    static let opener = "felan.opener"
    static let customCommand = "felan.customCommand"
    static let notifyWhenWaiting = "felan.notifyWhenWaiting"
    static let setupDone = "felan.setupDone"
  }

  private let daemonService: any DaemonService
  private let makeDaemonControl: (String?) -> any DaemonControlling
  private let makeVoiceService: (String) -> any VoiceService
  private let sessionOpener: any SessionOpening
  private let toolLocator: any ToolLocating
  private let defaults: UserDefaults

  @ObservationIgnored private var activationObserver: (any NSObjectProtocol)?
  @ObservationIgnored private var daemonTask: Task<Void, Never>?
  @ObservationIgnored private var daemonActionInProgress = false
  @ObservationIgnored private var previousWaitingIDs: Set<String>?
  @ObservationIgnored private var voiceTask: Task<Void, Never>?
  @ObservationIgnored private var voiceRetrySleep: Task<Void, Never>?
  @ObservationIgnored private var voiceConnection: (any VoiceService)?
  @ObservationIgnored private var activeVoiceMode: VoiceMode = .idle
  @ObservationIgnored private var requestedVoiceFocus: String?
  @ObservationIgnored private var callStartTask: Task<Void, Never>?
  @ObservationIgnored private var pendingCallStart = false
  @ObservationIgnored private var sendingCallStart = false
  @ObservationIgnored private var microphoneRequest: Task<Bool, Never>?
  @ObservationIgnored private var accessibilityTask: Task<Void, Never>?
  @ObservationIgnored private var folderPanel: NSOpenPanel?
  @ObservationIgnored private var latestOpen: UUID?

  init(daemonService: any DaemonService = DaemonClient(),
       makeDaemonControl: @escaping (String?) -> any DaemonControlling = { DaemonControl(felanPath: $0) },
       makeVoiceService: @escaping (String) -> any VoiceService = { VoiceClient(felanPath: $0, version: bundleVersion) },
       sessionOpener: any SessionOpening = SessionOpener(), toolLocator: any ToolLocating = ShellToolLocator(),
       defaults: UserDefaults = .standard) {
    self.daemonService = daemonService
    self.makeDaemonControl = makeDaemonControl
    self.makeVoiceService = makeVoiceService
    self.sessionOpener = sessionOpener
    self.toolLocator = toolLocator
    self.defaults = defaults
  }

  isolated deinit {
    if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
    daemonTask?.cancel()
    voiceRetrySleep?.cancel()
    voiceTask?.cancel()
    callStartTask?.cancel()
    accessibilityTask?.cancel()
  }

  // MARK: Derived state

  /// True while a voice call or push-to-talk is active.
  var inVoice: Bool { voice.phase != .off }
  /// The voice row shows during voice and while a voice problem waits to be dismissed.
  var voiceShown: Bool { inVoice || voiceProblem != nil }
  var waitingCount: Int { sessions.filter { $0.run == .waiting }.count }
  var focusedSession: SessionSummary? { voice.focus.flatMap { id in sessions.first { $0.id == id } } }

  // MARK: Lifecycle

  /// Called once at launch: loads settings, locates tools, connects to the daemon and voice engine.
  func start() {
    guard activationObserver == nil else { return }
    if let savedOpener { opener = savedOpener }
    customCommand = defaults.string(forKey: Preference.customCommand) ?? ""
    notifyWhenWaiting = defaults.object(forKey: Preference.notifyWhenWaiting) as? Bool ?? true
    openAtLogin = LoginItem.isEnabled
    screen = defaults.bool(forKey: Preference.setupDone) ? .home : .setup
    refreshPermissions()
    activationObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: NSApp, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.refreshPermissions() }
    }

    // The daemon socket needs no tool paths, so polling starts before the login-shell lookup finishes.
    startDaemonLoop()
    Task { [weak self, toolLocator] in
      let paths = await toolLocator.locate()
      guard let self else { return }
      tools = paths
      installedOpeners = sessionOpener.installedOpeners(tools: paths)
      startVoiceLoop()
      if savedOpener == nil {
        let suggested = await sessionOpener.defaultOpener(tools: paths)
        if savedOpener == nil { opener = suggested }
      }
    }
  }

  private var savedOpener: OpenerKind? {
    defaults.string(forKey: Preference.opener).flatMap(OpenerKind.init(rawValue:))
  }

  // MARK: Sessions

  func openSession(_ id: String) {
    guard let session = sessions.first(where: { $0.id == id }) else { return }
    open(OpenRequest(sessionID: id, folder: session.cwd), title: session.title)
  }

  func newSession(in folder: String) {
    open(OpenRequest(sessionID: nil, folder: folder), title: "New session")
  }

  /// Shows an open panel to pick a folder, then starts a session there.
  func chooseFolderForNewSession() {
    guard folderPanel == nil else { return }
    let panel = NSOpenPanel()
    panel.title = "Choose a folder for the new session"
    panel.prompt = "Choose"
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    folderPanel = panel
    presenter?.hidePanel()
    NSApp.activate()
    panel.begin { [weak self, weak panel] response in
      guard let self else { return }
      let folder = panel?.url?.path
      folderPanel = nil
      if response == .OK, let folder { newSession(in: folder) }
    }
  }

  func retryFailedOpen() {
    guard let failure = openFailure else { return }
    open(failure.request, title: failure.title)
  }

  func dismissFailure() { openFailure = nil }

  /// Moves the search highlight by `delta` rows.
  func movePick(_ delta: Int) {
    let last = max(0, searchResults.count - 1)
    pick = min(last, max(0, pick + delta))
  }

  /// Opens the highlighted search result.
  func openPicked() {
    let results = searchResults
    guard results.indices.contains(pick) else { return }
    openSession(results[pick].id)
  }

  private var searchResults: [SessionSummary] {
    SessionPresentation.results(sessions, query: query, showOlder: showOlder, now: .now)
  }

  private func open(_ request: OpenRequest, title: String) {
    presenter?.hidePanel()
    query = ""
    pick = 0
    openFailure = nil
    let id = UUID()
    latestOpen = id
    Task { [weak self, sessionOpener, opener, customCommand, tools] in
      do {
        try await sessionOpener.open(request, with: opener, customCommand: customCommand, tools: tools)
      } catch {
        guard let self, latestOpen == id else { return }
        let (tool, exitCode): (String, Int32) = switch error {
        case OpenError.commandFailed(let tool, let code, _): (tool, code)
        case OpenError.toolMissing(let tool): (tool, 127)
        case OpenError.invalidCustomCommand: ("custom command", 2)
        default: (opener.rawValue, 1)
        }
        // The menu bar icon flags the failure; the notice waits in the panel until the user opens it.
        openFailure = OpenFailure(request: request, title: title, tool: tool, exitCode: exitCode)
      }
    }
  }

  // MARK: Voice

  func startCall() {
    guard daemon == .ready, voice.mode != .call, callStartTask == nil, !pendingCallStart, !sendingCallStart else { return }
    callStartTask = Task { [weak self] in
      guard let self else { return }
      defer { callStartTask = nil }
      micGranted = Permissions.microphoneGranted()
      let granted = micGranted ? true : await askForMicrophone()
      guard !Task.isCancelled, daemon == .ready else { return }
      guard granted else {
        voiceProblem = .micBlocked
        return
      }
      voiceProblem = nil
      guard tools.felan != nil else {
        voiceProblem = .dropped
        Self.logger.error("Cannot start a call without the felan executable.")
        return
      }
      pendingCallStart = true
      if let voiceConnection {
        await sendPendingCall(on: voiceConnection)
      } else {
        startVoiceLoop()
        voiceRetrySleep?.cancel()
      }
    }
  }

  func endCall() {
    cancelPendingCall()
    guard let voiceConnection else { return }
    Task { [weak self] in await self?.sendEndCall(on: voiceConnection) }
  }

  func dismissVoiceProblem() { voiceProblem = nil }


  /// The fix button of the current voice problem.
  func fixVoiceProblem() {
    switch voiceProblem {
    case .micBlocked:
      Permissions.openPrivacySettings(.microphone)
      dismissVoiceProblem()
    case .dropped: startCall()
    case nil: break
    }
  }

  // MARK: Daemon

  func startDaemon() { runDaemonAction(.start) }
  func stopDaemon() { runDaemonAction(.stop) }
  func restartDaemon() { runDaemonAction(.restart) }

  func showLogs() {
    if let url = makeDaemonControl(tools.felan).logURL() {
      if !NSWorkspace.shared.open(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
      return
    }
    let runtime = URL(fileURLWithPath: DaemonClient.defaultSocketPath).deletingLastPathComponent()
    let agent = ProcessInfo.processInfo.environment["FELAN_AGENT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
      ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".felan", directoryHint: .isDirectory)
    if let folder = [runtime, agent.appending(path: "logs")].first(where: {
      (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }) {
      NSWorkspace.shared.open(folder)
    }
  }

  // MARK: Setup and settings

  func requestMicrophone() {
    Task { [weak self] in _ = await self?.askForMicrophone() }
  }

  func openAccessibilitySettings() {
    Permissions.promptAccessibility()
    Permissions.openPrivacySettings(.accessibility)
    accessibilityGranted = Permissions.accessibilityGranted()
    guard screen == .setup, !accessibilityGranted, accessibilityTask == nil else { return }
    // The panel closes while System Settings is in front, so keep checking until the user decides.
    accessibilityTask = Task { [weak self] in
      defer { self?.accessibilityTask = nil }
      while true {
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        guard let self, screen == .setup else { return }
        accessibilityGranted = Permissions.accessibilityGranted()
        if accessibilityGranted { return }
      }
    }
  }

  func finishSetup() {
    defaults.set(true, forKey: Preference.setupDone)
    screen = .home
    accessibilityTask?.cancel()
  }

  func openSettings() { presenter?.showSettings() }

  func setOpener(_ kind: OpenerKind) {
    opener = kind
    defaults.set(kind.rawValue, forKey: Preference.opener)
  }

  func setCustomCommand(_ command: String) {
    customCommand = command
    defaults.set(command, forKey: Preference.customCommand)
  }

  func setOpenAtLogin(_ on: Bool) {
    do { try LoginItem.set(on) } catch {
      Self.logger.error("Could not change the login item: \(error.localizedDescription, privacy: .private)")
    }
    openAtLogin = LoginItem.isEnabled
  }

  /// True when the running voice engine accepts settings changes.
  var canChangeVoiceSettings: Bool { voiceConnection != nil && voice.choices != nil }

  /// The engine saves the change to Felan's global voice settings and reports it back in its status.
  func setVoiceSetting(_ change: VoiceSettingChange) {
    guard canChangeVoiceSettings, let voiceConnection else { return }
    Task {
      do { try await voiceConnection.send(.setting(change)) } catch {
        Self.logger.error("Could not change the voice settings: \(error.localizedDescription, privacy: .private)")
      }
    }
  }

  func setNotifyWhenWaiting(_ on: Bool) {
    notifyWhenWaiting = on
    defaults.set(on, forKey: Preference.notifyWhenWaiting)
  }

  func quit() { NSApp.terminate(nil) }

  private func refreshPermissions() {
    micGranted = Permissions.microphoneGranted()
    accessibilityGranted = Permissions.accessibilityGranted()
  }

  private func askForMicrophone() async -> Bool {
    if let microphoneRequest { return await microphoneRequest.value }
    let request = Task { await Permissions.requestMicrophone() }
    microphoneRequest = request
    let granted = await request.value
    micGranted = granted
    microphoneRequest = nil
    return granted
  }
}

extension AppModel {
  private enum DaemonAction {
    case start, stop, restart
  }

  private func startDaemonLoop() {
    guard daemonTask == nil, !daemonActionInProgress else { return }
    daemonTask = Task { [weak self, daemonService] in
      let clock = ContinuousClock()
      let interval = Duration.seconds(3)
      var backoff = interval
      var connected = false
      var nextSubscriptions = clock.now

      while !Task.isCancelled, self != nil {
        var nextPoll = clock.now + interval
        do {
          if !connected {
            let info = try await daemonService.connect()
            try Task.checkCancellation()
            connected = true
            self?.daemonInfo = info
            self?.daemon = .ready
            self?.startVoiceLoop()
          }

          let sessions = try await daemonService.sessions()
          try Task.checkCancellation()
          self?.publishSessions(sessions)

          if clock.now >= nextSubscriptions {
            let subscriptions = try await daemonService.subscriptions()
            try Task.checkCancellation()
            self?.subscriptions = subscriptions
            nextSubscriptions = clock.now + .seconds(60)
          }
          backoff = interval
        } catch {
          guard !Task.isCancelled else { break }
          connected = false
          if (error as? DaemonError) == .notRunning {
            self?.clearStoppedDaemon()
            self?.noteCallDropped()
            await self?.stopVoiceLoop()
            nextSubscriptions = clock.now
            backoff = interval
          } else {
            Self.logger.error("Daemon poll failed: \(error.localizedDescription, privacy: .private)")
            await daemonService.disconnect()
            nextPoll = clock.now + backoff
            backoff = min(backoff * 2, .seconds(30))
          }
        }
        do { try await clock.sleep(until: nextPoll) } catch { break }
      }
      await daemonService.disconnect()
    }
  }

  private func publishSessions(_ sessions: [SessionSummary]) {
    self.sessions = sessions
    updateVoiceFocus()
    var waitingIDs = Set<String>()
    for session in sessions where session.run == .waiting && waitingIDs.insert(session.id).inserted {
      if notifyWhenWaiting, previousWaitingIDs?.contains(session.id) == false {
        Notifier.shared.notifyWaiting(session: session)
      }
    }
    previousWaitingIDs = waitingIDs
  }

  private func clearStoppedDaemon() {
    daemon = .stopped
    daemonInfo = nil
    sessions = []
    subscriptions = []
  }

  private func runDaemonAction(_ action: DaemonAction) {
    guard !daemonActionInProgress, daemon == (action == .start ? .stopped : .ready), let felanPath = tools.felan else {
      return
    }
    daemonActionInProgress = true
    daemon = action == .stop ? .stopping : .starting
    let poll = daemonTask
    poll?.cancel()
    let control = makeDaemonControl(felanPath)
    Task { [weak self] in
      guard let self else { return }
      if action != .start {
        cancelPendingCall()
        if let voiceConnection, inVoice || sendingCallStart { await sendEndCall(on: voiceConnection) }
        await stopVoiceLoop()
        voiceProblem = nil
      }
      if let poll {
        await daemonService.disconnect()
        await poll.value
      }
      daemonTask = nil

      do {
        switch action {
        case .start: try await control.start()
        case .stop:
          try await control.stop()
          clearStoppedDaemon()
        case .restart: try await control.restart()
        }
      } catch {
        daemon = .stopped
        Self.logger.error("Daemon \(String(describing: action)) failed: \(error.localizedDescription, privacy: .private)")
      }
      daemonActionInProgress = false
      startDaemonLoop()
    }
  }
}

extension AppModel {
  private func startVoiceLoop() {
    guard voiceTask == nil, daemon == .ready, let felanPath = tools.felan else { return }
    let service = makeVoiceService(felanPath)
    voiceTask = Task { [weak self] in
      var backoff = Duration.seconds(2)
      while !Task.isCancelled, self?.daemon == .ready {
        var connectedAt: ContinuousClock.Instant?
        do {
          try await service.connect()
          try Task.checkCancellation()
          if self?.daemon == .ready {
            connectedAt = .now
            self?.voiceConnection = service
            self?.updateVoiceFocus()
            await self?.sendPendingCall(on: service)

            for await status in await service.statuses() {
              guard !Task.isCancelled, self != nil else { break }
              self?.receiveVoiceStatus(status)
            }
          }
        } catch {
          if !Task.isCancelled {
            Self.logger.error("Voice connection failed: \(error.localizedDescription, privacy: .private)")
          }
        }
        self?.voiceConnection = nil
        self?.requestedVoiceFocus = nil
        if !Task.isCancelled { self?.voiceConnectionLost() }
        await service.disconnect()
        guard !Task.isCancelled, self?.daemon == .ready else { break }
        if self?.pendingCallStart == true { continue }
        if let connectedAt, connectedAt.duration(to: .now) >= .seconds(30) { backoff = .seconds(2) }
        let delay = backoff
        let sleep = Task { do { try await Task.sleep(for: delay) } catch {} }
        self?.voiceRetrySleep = sleep
        await sleep.value
        self?.voiceRetrySleep = nil
        backoff = min(backoff * 2, .seconds(60))
      }
    }
  }

  private func stopVoiceLoop() async {
    cancelPendingCall()
    voiceTask?.cancel()
    voiceRetrySleep?.cancel()
    await voiceTask?.value
    voiceTask = nil
    resetVoiceStatus()
  }

  private func noteCallDropped() {
    if voiceProblem != .micBlocked, (inVoice && voice.mode == .call) || pendingCallStart {
      voiceProblem = .dropped
    }
  }

  private func voiceConnectionLost() {
    noteCallDropped()
    pendingCallStart = false
    resetVoiceStatus()
  }

  private func resetVoiceStatus() {
    activeVoiceMode = .idle
    voice = .off
  }

  private func receiveVoiceStatus(_ received: VoiceStatus) {
    var status = received
    let attemptingVoice = status.phase != .off && (!inVoice || (status.mode == .call && activeVoiceMode != .call))
    if attemptingVoice { micGranted = Permissions.microphoneGranted() }
    if (attemptingVoice && !micGranted) || (status.error != voice.error && Self.isMicrophonePermissionError(status.error)) {
      voiceProblem = .micBlocked
    } else if status.error == "Voice connection dropped", inVoice, voice.mode == .call, voiceProblem != .micBlocked {
      voiceProblem = .dropped
    } else if attemptingVoice, micGranted {
      voiceProblem = nil
    }

    if status.phase == .off {
      activeVoiceMode = .idle
      status.captions = []
    } else {
      // The engine reports idle mode after key-up, while it finishes the push-to-talk reply.
      if status.mode != .idle { activeVoiceMode = status.mode }
    }
    voice = status
  }

  private static func isMicrophonePermissionError(_ error: String?) -> Bool {
    guard let message = error?.lowercased() else { return false }
    let isInput = ["microphone", "mic access", "mic permission", "audio input", "input device", "capture"]
      .contains(where: message.contains)
    return isInput && ["permission", "denied", "not authorized", "not authorised", "not permitted"].contains(where: message.contains)
  }

  private func cancelPendingCall() {
    callStartTask?.cancel()
    pendingCallStart = false
  }

  private func sendPendingCall(on service: any VoiceService) async {
    guard pendingCallStart, daemon == .ready else { return }
    pendingCallStart = false
    sendingCallStart = true
    defer { sendingCallStart = false }
    do { try await service.send(.callStart) } catch {
      guard !Task.isCancelled, daemon == .ready else { return }
      voiceProblem = .dropped
      Self.logger.error("Could not start the call: \(error.localizedDescription, privacy: .private)")
    }
  }

  private func sendEndCall(on service: any VoiceService) async {
    do { try await service.send(.callEnd) } catch {
      Self.logger.error("Could not end the call: \(error.localizedDescription, privacy: .private)")
    }
  }

  private func updateVoiceFocus() {
    guard panelOpen, !SessionPresentation.searchQuery(query).isEmpty, let voiceConnection else {
      requestedVoiceFocus = nil
      return
    }
    let results = searchResults
    guard results.indices.contains(pick) else {
      requestedVoiceFocus = nil
      return
    }
    let id = results[pick].id
    guard id != requestedVoiceFocus else { return }
    requestedVoiceFocus = id
    Task { [weak self] in
      guard self?.requestedVoiceFocus == id else { return }
      do { try await voiceConnection.send(.focus(session: id)) } catch {
        Self.logger.error("Could not focus the voice session: \(error.localizedDescription, privacy: .private)")
      }
    }
  }
}
