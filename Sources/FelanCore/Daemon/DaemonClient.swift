import Darwin
import Foundation

public actor DaemonClient: DaemonService {
  public static var defaultSocketPath: String { "/private/tmp/felan-\(getuid())-daemon-v1/production/ipc.sock" }
  public static let defaultClientVersion = "felan-mac/0.1.0"

  private struct Link: Sendable {
    let id: UUID
    let socket: DaemonSocket
    let hello: Task<DaemonWire.Hello, any Error>
    let reader: Task<Void, Never>
  }

  private struct PendingReply {
    let continuation: CheckedContinuation<Data, any Error>
    let timeout: Task<Void, Never>
  }

  private struct CachedQuestion {
    let revision: UInt64
    let question: PendingQuestion?
  }

  private let socketPath: String
  private let clientVersion: String
  private var link: Link?
  private var buffer = Data()
  private var pending: [String: PendingReply] = [:]
  private var questions: [String: CachedQuestion] = [:]
  private var listing: (id: UUID, task: Task<[SessionSummary], any Error>)?

  public init(socketPath: String = DaemonClient.defaultSocketPath, clientVersion: String = DaemonClient.defaultClientVersion) {
    self.socketPath = socketPath
    self.clientVersion = clientVersion
  }

  deinit {
    link?.reader.cancel()
    link?.socket.close()
  }

  public func connect() async throws -> DaemonInfo {
    let (_, hello) = try await ready()
    return DaemonInfo(daemonVersion: hello.daemonVersion, clientVersion: clientVersion)
  }

  public func disconnect() {
    if let id = link?.id { close(id, error: .disconnected) }
  }

  public func sessions() async throws -> [SessionSummary] {
    try Task.checkCancellation()
    if let listing { return try await listing.task.value }
    let id = UUID()
    let task = Task { try await loadSessions() }
    listing = (id, task)
    defer { if listing?.id == id { listing = nil } }
    return try await task.value
  }

  public func subscriptions() async throws -> [Subscription] {
    let (id, _) = try await ready()
    let result: DaemonWire.HostSubscriptions = try await request("host.subscriptions", DaemonWire.Empty(), on: id)
    return result.subscriptions.map { $0.subscription() }
  }

  private func ready() async throws -> (UUID, DaemonWire.Hello) {
    try Task.checkCancellation()
    let link = try link ?? open()
    let hello = try await link.hello.value
    guard self.link?.id == link.id else { throw DaemonError.disconnected }
    return (link.id, hello)
  }

  private func open() throws -> Link {
    let socket = try DaemonSocket(path: socketPath)
    let id = UUID()
    let reader = Task { [weak self, chunks = socket.chunks] in
      do {
        for try await chunk in chunks {
          guard await self?.receive(chunk, on: id) == true else { return }
        }
      } catch {}
      await self?.close(id, error: .disconnected)
    }
    let hello = Task<DaemonWire.Hello, any Error> {
      do {
        return try await request("hello", DaemonWire.HelloParams(clientVersion: clientVersion), on: id, timeout: .seconds(2))
      } catch {
        close(id, error: .disconnected)
        throw error
      }
    }
    let link = Link(id: id, socket: socket, hello: hello, reader: reader)
    self.link = link
    return link
  }

  private func request<Params: Encodable, Result: Decodable>(
    _ operation: String, _ params: Params, session: String? = nil, on connectionID: UUID, timeout: Duration = .seconds(10)
  ) async throws -> Result {
    guard let link, link.id == connectionID else { throw DaemonError.disconnected }
    let id = DaemonWire.requestID()
    var outgoing = try JSONEncoder().encode(DaemonWire.Request(id: id, op: operation, session: session, params: params))
    outgoing.append(10)
    let frame: Data = try await withCheckedThrowingContinuation { continuation in
      let deadline = ContinuousClock.now + timeout
      let timer = Task { [weak self] in
        do { try await ContinuousClock().sleep(until: deadline) } catch { return }
        await self?.replyTimedOut(id, on: connectionID)
      }
      pending[id] = PendingReply(continuation: continuation, timeout: timer)
      do { try link.socket.send(outgoing) } catch { close(connectionID, error: .disconnected) }
    }
    let response: DaemonWire.Response<Result>
    do { response = try JSONDecoder().decode(DaemonWire.Response<Result>.self, from: frame) }
    catch { throw DaemonError.protocolError("Invalid daemon response to \(operation).") }
    return try response.value()
  }

  private func replyTimedOut(_ id: String, on connectionID: UUID) {
    guard pending[id] != nil else { return }
    close(connectionID, error: .disconnected)
  }

  private func receive(_ chunk: Data, on id: UUID) -> Bool {
    guard link?.id == id else { return false }
    let maxFrameBytes = 32 * 1_024 * 1_024
    var start = chunk.startIndex
    while start < chunk.endIndex {
      let newline = chunk[start...].firstIndex(of: 10)
      let end = newline ?? chunk.endIndex
      guard buffer.count + (end - start) <= maxFrameBytes else {
        close(id, error: .protocolError("Daemon frame exceeds the size limit."))
        return false
      }
      buffer.append(contentsOf: chunk[start..<end])
      guard newline != nil else { break }
      guard let header = try? JSONDecoder().decode(DaemonWire.ReplyHeader.self, from: buffer) else {
        close(id, error: .protocolError("Invalid daemon frame."))
        return false
      }
      if let reply = header.re, let request = pending.removeValue(forKey: reply) {
        request.timeout.cancel()
        request.continuation.resume(returning: buffer)
      }
      buffer.removeAll()
      start = end + 1
    }
    return true
  }

  private func close(_ id: UUID, error: DaemonError) {
    guard let link, link.id == id else { return }
    self.link = nil
    link.socket.close()
    link.reader.cancel()
    buffer.removeAll()
    questions.removeAll()
    listing = nil
    let outstanding = pending
    pending.removeAll()
    for request in outstanding.values {
      request.timeout.cancel()
      request.continuation.resume(throwing: error)
    }
  }

  private func loadSessions() async throws -> [SessionSummary] {
    let (id, hello) = try await ready()
    let cachedQuestions = questions
    let cap = 500
    var entries: [DaemonWire.SessionEntry] = []
    var sessions = Set<String>()
    var seenCursors = Set<String>()
    var cursor: String?
    repeat {
      let params = DaemonWire.PageParams(limit: min(100, cap - entries.count), cursor: cursor)
      let page: DaemonWire.SessionPage = try await request("sessions.list", params, on: id)
      for entry in page.entries where entries.count < cap && sessions.insert(entry.session).inserted {
        entries.append(entry)
      }
      cursor = page.cursor
      if let cursor, !seenCursors.insert(cursor).inserted { break }
    } while entries.count < cap && seenCursors.count < cap && cursor != nil

    var subagents: [String: Int] = [:]
    let waiting = Set(entries.lazy.filter { $0.parent == nil && $0.run.state == .waiting }.map(\.session))
    if link?.id == id { questions = questions.filter { waiting.contains($0.key) } }
    for entry in entries where entry.parent != nil && entry.run.state == .running {
      subagents[entry.root, default: 0] += 1
    }
    var summaries: [SessionSummary] = []
    for entry in entries where entry.parent == nil {
      var pendingQuestion: PendingQuestion?
      if entry.run.state == .waiting {
        if let cached = cachedQuestions[entry.session], cached.revision == entry.revision {
          pendingQuestion = cached.question
        } else {
          pendingQuestion = await question(for: entry, identity: hello.identity, on: id)
        }
      }
      summaries.append(entry.summary(subagents: subagents[entry.session, default: 0], question: pendingQuestion))
    }
    return summaries
  }

  private func question(for entry: DaemonWire.SessionEntry, identity: DaemonWire.Identity, on id: UUID) async -> PendingQuestion? {
    guard link?.id == id else { return nil }
    do {
      let attachment: DaemonWire.Attachment = try await request("attach", DaemonWire.AttachParams(expected: identity), session: entry.session, on: id)
      let _: DaemonWire.Empty = try await request("detach", DaemonWire.DetachParams(attachmentId: attachment.attachmentId), session: entry.session, on: id)
      guard let snapshot = attachment.snapshot else { return nil }
      let question = snapshot.pendingQuestion
      if let revision = snapshot.revision ?? entry.revision, link?.id == id {
        questions[entry.session] = CachedQuestion(revision: revision, question: question)
      }
      return question
    } catch { return nil }
  }
}
