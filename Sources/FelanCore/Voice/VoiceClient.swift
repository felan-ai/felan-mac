import Foundation

public actor VoiceClient: VoiceService {
  private let felanPath: String?
  private let version: String
  private let agentDir: String
  private let temporaryDirectory: String
  private let clock = ContinuousClock()

  private var id: UUID?
  private var socket: VoiceSocket?
  private var ready = false
  private var reader: Task<Void, Never>?
  private var stream = AsyncStream<VoiceStatus> { $0.finish() }
  private var publish: AsyncStream<VoiceStatus>.Continuation?

  public init(felanPath: String?, version: String, agentDir: String? = nil, temporaryDirectory: String? = nil) {
    let environment = ProcessInfo.processInfo.environment
    let home = environment["HOME"] ?? NSHomeDirectory()
    let defaultAgentDir = home.isEmpty ? ".felan" : home + "/.felan"
    self.felanPath = felanPath
    self.version = version
    self.agentDir = VoiceEndpoint.resolve(agentDir ?? environment["FELAN_AGENT_DIR"] ?? defaultAgentDir)
    let systemTemp = ["TMPDIR", "TMP", "TEMP"].compactMap { environment[$0] }.first { !$0.isEmpty }
    self.temporaryDirectory = VoiceEndpoint.resolve(temporaryDirectory ?? systemTemp ?? "/tmp")
  }

  public func connect() async throws {
    disconnect()
    let newID = UUID()
    id = newID
    (stream, publish) = AsyncStream.makeStream()

    do {
      let path = try VoiceEndpoint.path(agentDir: agentDir, temporaryDirectory: temporaryDirectory)
      let hello = try VoiceWire.hello(version: version)
      let (connected, deadline) = try await open(path: path, id: newID)
      try requireConnection(newID)
      socket = connected

      let timeout = Task { [weak self, clock] in
        do { try await clock.sleep(until: deadline) } catch { return }
        await self?.expireHandshake(newID)
      }
      defer { timeout.cancel() }

      var frames = VoiceWire.Reader(connected.input)
      let initial: VoiceStatus
      do {
        initial = try await withTaskCancellationHandler {
          guard let frame = try await frames.next() else { throw VoiceError.disconnected }
          try VoiceWire.checkHello(frame)
          try await connected.write(hello)
          // The global talk key is armed only while a connected client reports focus.
          try await connected.write(VoiceWire.command(.window(focused: true)))
          guard let frame = try await frames.next() else { throw VoiceError.disconnected }
          return try VoiceWire.status(frame)
        } onCancel: {
          connected.close()
        }
      } catch {
        try requireConnection(newID)
        if clock.now >= deadline { throw VoiceError.engineUnavailable("Voice control handshake timed out.") }
        throw error
      }
      try requireConnection(newID)
      guard clock.now < deadline else { throw VoiceError.engineUnavailable("Voice control handshake timed out.") }
      publish?.yield(initial)
      ready = true

      reader = Task { [weak self, frames, publish] in
        var frames = frames
        defer { publish?.finish() }
        do {
          while let frame = try await frames.next() {
            publish?.yield(try VoiceWire.status(frame))
          }
        } catch {}
        await self?.endConnection(newID)
      }
    } catch {
      endConnection(newID)
      try Task.checkCancellation()
      throw error
    }
  }

  /// Get one stream per connect attempt. It buffers the initial status and finishes on disconnect or failure.
  /// Reacquire the stream after reconnecting. Use one consumer per stream.
  public func statuses() -> AsyncStream<VoiceStatus> { stream }

  public func send(_ command: VoiceCommand) async throws {
    guard ready, let socket, let id else { throw VoiceError.disconnected }
    try Task.checkCancellation()
    let frame = try VoiceWire.command(command)
    do {
      try await socket.write(frame)
    } catch {
      endConnection(id)
      throw error
    }
    guard self.id == id else { throw VoiceError.disconnected }
  }

  public func disconnect() {
    if let id { endConnection(id) }
  }

  private func requireConnection(_ id: UUID) throws {
    try Task.checkCancellation()
    guard self.id == id else { throw VoiceError.disconnected }
  }

  private func expireHandshake(_ id: UUID) {
    if self.id == id, !ready { socket?.close() }
  }

  private func endConnection(_ id: UUID) {
    guard self.id == id else { return }
    self.id = nil
    ready = false
    reader?.cancel()
    reader = nil
    socket?.close()
    socket = nil
    publish?.finish()
    publish = nil
  }

  private func open(path: String, id: UUID) async throws -> (VoiceSocket, ContinuousClock.Instant) {
    try requireConnection(id)
    if let socket = try VoiceSocket.open(path: path) { return (socket, clock.now + .seconds(10)) }
    guard let felanPath else { throw VoiceError.felanMissing }

    let deadline = clock.now + .seconds(8)
    try launchEngine(felanPath)
    var delay = Duration.milliseconds(25)
    while clock.now < deadline {
      try requireConnection(id)
      if let socket = try VoiceSocket.open(path: path) { return (socket, deadline) }
      try await clock.sleep(until: min(deadline, clock.now + delay))
      delay = min(delay * 2, .milliseconds(200))
    }
    try requireConnection(id)
    throw VoiceError.engineUnavailable("Voice engine did not become ready within 8 seconds.")
  }

  private func launchEngine(_ path: String) throws {
    let process = Process()
    let executable = URL(fileURLWithPath: path)
    process.executableURL = executable
    process.arguments = ["voice", "--background"]
    var environment = ProcessInfo.processInfo.environment
    environment["FELAN_AGENT_DIR"] = agentDir
    environment["TMPDIR"] = temporaryDirectory
    // The npm launcher uses env node, and Finder's PATH may not include Node next to Felan.
    let inheritedPath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
    environment["PATH"] = executable.deletingLastPathComponent().path + ":" + inheritedPath
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch {
      throw VoiceError.engineUnavailable("Could not start the voice engine: \(error.localizedDescription)")
    }
  }
}
