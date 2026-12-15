import Darwin
import Dispatch
import Foundation
import Testing
@testable import FelanCore

@Suite struct DaemonClientTests {
  @Test func helloPagesAndCachesQuestionsByRevision() async throws {
    try await withFakeDaemon { listener in
      let peer = try listener.accept()
      try peer.hello()
      for (revision, shouldAttach) in [(4, true), (4, false), (5, true)] {
        let first = try peer.request("sessions.list")
        try first.requireParam("limit", equals: 100)
        try first.requireParam("cursor", equals: nil as String?)
        try peer.accept(first, ["entries": [
          session("root", state: "waiting", revision: revision, preview: "Session preview", model: "model-a"),
          session("child", root: "root", parent: "root", state: "running"),
        ], "cursor": "other-page"])
        let second = try peer.request("sessions.list")
        try second.requireParam("cursor", equals: "other-page")
        try peer.accept(second, ["entries": [
          session("grandchild", root: "root", parent: "child", state: "running"),
          session("idle-child", root: "root", parent: "child"),
          session("independent"),
        ]])
        guard shouldAttach else { continue }
        let attach = try peer.request("attach", session: "root")
        guard let expected = attach.params["expected"] as? [String: Any],
              NSDictionary(dictionary: expected) == NSDictionary(dictionary: identity) else { throw FakeDaemonError("Wrong expected identity") }
        let request: [String: Any] = revision == 4
          ? ["kind": "select", "title": "Choosé a build", "choices": [["title": "Debug"], ["title": "Release"]]]
          : ["kind": "tool_approval", "summary": "Run this tool?", "options": [["title": "Allow"]]]
        try peer.accept(attach, ["attachmentId": "binding", "snapshot": ["revision": revision, "interactions": [
          ["id": "answered", "state": "answered", "request": ["kind": "confirm", "title": "Old question"]],
          ["id": "question-\(revision)", "state": "deferred", "request": request],
        ]]], split: true)
        let detach = try peer.request("detach", session: "root")
        try detach.requireParam("attachmentId", equals: "binding")
        try peer.accept(detach, [:])
      }
    } run: { client in
      let connected = try await client.connect()
      #expect(connected == DaemonInfo(daemonVersion: "test-daemon", clientVersion: "test-app"))
      let first = try await client.sessions()
      #expect(first.map(\.id) == ["root", "independent"])
      let root = try #require(first.first)
      #expect(root.title == "Session preview")
      #expect(root.cwd == "/tmp/work")
      #expect(root.model == "model-a")
      #expect(root.run == .waiting)
      #expect(root.lastActivity == Date(timeIntervalSince1970: 1_700_000_000.125))
      #expect(root.subagents == 2)
      #expect(root.question == PendingQuestion(interactionID: "question-4", text: "Choosé a build", choices: ["Debug", "Release"]))
      #expect(first.last?.title == "Untitled session")
      #expect(first.last?.model == "")
      let next = try await client.sessions()
      #expect(next == first)
      let refreshed = try await client.sessions()
      #expect(refreshed.first?.question == PendingQuestion(interactionID: "question-5", text: "Run this tool?", choices: ["Allow"]))
    }
  }

  @Test func multiplexesRepliesAndPreservesStaleSubscriptionWindows() async throws {
    try await withFakeDaemon { listener in
      let peer = try listener.accept()
      try peer.hello()
      let first = try peer.readRequest()
      let second = try peer.readRequest()
      guard Set([first.operation, second.operation]) == ["sessions.list", "host.subscriptions"] else {
        throw FakeDaemonError("Expected two inflight requests")
      }
      let usage: [[String: Any]] = [
        ["provider": "anthropic", "modelProvider": "test", "label": "Original", "windows": [
          ["label": "5h", "usedPercent": 21.5, "resetAt": "2026-01-02T03:04:05.789Z"],
          ["label": "Week", "usedPercent": 54],
        ], "error": ["code": "HTTP_ERROR"]],
        ["provider": "codex", "label": "Original", "windows": [["label": "Other 3h", "usedPercent": 1]]],
        ["provider": "openai", "label": "Original", "windows": []],
        ["provider": "xai", "label": "Original", "windows": []],
        ["provider": "other", "label": "Other provider", "windows": []],
      ]
      for request in [second, first] {
        try peer.send(["v": 1, "session": "root", "change": ["type": "event"]])
        if request.operation == "host.subscriptions" {
          guard request.params.isEmpty else { throw FakeDaemonError("Expected empty subscription params") }
          try peer.accept(request, ["subscriptions": usage])
        } else {
          try peer.accept(request, ["entries": [session("root", title: "Project")]])
        }
      }
    } run: { client in
      async let sessions = client.sessions()
      async let subscriptions = client.subscriptions()
      let summaries = try await sessions
      #expect(summaries.map(\.title) == ["Project"])
      let result = try await subscriptions
      #expect(result.map(\.label) == ["Claude", "Codex", "OpenAI", "Grok", "Other provider"])
      #expect(result.first?.error == "HTTP_ERROR")
      #expect(result.first?.windows == [
        UsageWindow(label: "5-hour", usedPercent: 21.5, resetAt: Date(timeIntervalSince1970: 1_767_323_045.789)),
        UsageWindow(label: "Weekly", usedPercent: 54, resetAt: nil),
      ])
      #expect(result[1].windows.first?.label == "Other 3h")
    }
  }

  @Test func waitingQuestionFailuresDoNotDiscardSessions() async throws {
    try await withFakeDaemon { listener in
      let peer = try listener.accept()
      try peer.hello()
      for pass in 0..<2 {
        try peer.accept(peer.request("sessions.list"), ["entries": [
          session("gone", state: "waiting"), session("malformed", state: "waiting"), session("other", state: "waiting"),
        ]])
        try peer.reject(peer.request("attach", session: "gone"))
        try peer.accept(peer.request("attach", session: "malformed"), ["attachmentId": "binding", "snapshot": ["invalid": true]])
        try peer.accept(peer.request("detach", session: "malformed"), [:])
        if pass == 0 {
          try peer.accept(peer.request("attach", session: "other"), ["attachmentId": "binding", "snapshot": ["revision": 0, "interactions": [
            ["id": "dependency", "state": "waiting", "request": ["kind": "dependency", "message": "Install a dependency?"]],
          ]]])
          try peer.accept(peer.request("detach", session: "other"), [:])
        }
      }
    } run: { client in
      for _ in 0..<2 {
        let summaries = try await client.sessions()
        #expect(summaries.map(\.question) == [nil, nil, PendingQuestion(interactionID: "dependency", text: "Install a dependency?")])
      }
    }
  }

  @Test func mapsErrorsAndReconnectsAfterDrop() async throws {
    try await withFakeDaemon { listener in
      do {
        let first = try listener.accept()
        try first.hello()
        try first.reject(first.request("sessions.list"))
        try first.reject(first.request("host.subscriptions"), outcome: "indeterminate")
        _ = try first.request("sessions.list")
      }
      let next = try listener.accept()
      try next.hello()
      try next.accept(next.request("host.subscriptions"), ["subscriptions": []])
    } run: { client in
      let rejected = DaemonError.rejected(code: "busy", message: "Try again")
      await #expect(throws: rejected) { try await client.sessions() }
      await #expect(throws: rejected) { try await client.subscriptions() }
      await #expect(throws: DaemonError.disconnected) { try await client.sessions() }
      let recovered = try await client.subscriptions()
      #expect(recovered.isEmpty)
    }
  }

  @Test func mapsControlMismatchToProtocolError() async throws {
    try await withFakeDaemon { listener in
      let peer = try listener.accept()
      let request = try peer.request("hello")
      try peer.send(["control": 1, "re": request.id, "outcome": "mismatch", "supportedProtocol": 2])
    } run: { client in
      await #expect(throws: DaemonError.protocolError("Daemon protocol mismatch.")) { try await client.connect() }
    }
  }

  @Test func closesSilentConnectionAfterHelloDeadline() async throws {
    try await withFakeDaemon { listener in
      let peer = try listener.accept()
      _ = try peer.request("hello")
      try peer.requireEOF()
    } run: { client in
      await #expect(throws: DaemonError.disconnected) { try await client.connect() }
    }
  }

  @Test func mapsMissingOrStaleSocketToNotRunning() async throws {
    let path = "/tmp/fm-\(UUID().uuidString)/ipc.sock"
    await #expect(throws: DaemonError.notRunning) { try await DaemonClient(socketPath: path).connect() }
    // A stale socket is bound with nothing listening. Closing a listening socket is not enough: a
    // process that another test starts at the same moment can inherit it and keep it listening.
    let stale = try FakeDaemonListener(listening: false)
    defer { stale.close(); stale.removeDirectory() }
    await #expect(throws: DaemonError.notRunning) { try await DaemonClient(socketPath: stale.path).connect() }
  }

  @Test func makesLowercaseUUIDv7WithUnixMillisecondTimestamp() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000.125)
    let ids = (0..<100).map { _ in DaemonWire.requestID(now: now) }
    try #require(ids.allSatisfy(isUUIDv7))
    #expect(Set(ids).count == ids.count)
    let timestamp = ids[0].prefix(13).filter { $0 != "-" }
    #expect(UInt64(timestamp, radix: 16) == 1_700_000_000_125)
  }
}

private func isUUIDv7(_ id: String) -> Bool {
  id.wholeMatch(of: /[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}/) != nil
}

private let identity = ["namespaceId": "production", "instanceId": "fixture", "agentDir": "/tmp/agent", "rootSet": ["/tmp/agent"]] as [String: any Sendable]

private func session(_ id: String, root: String? = nil, parent: String? = nil, state: String = "idle",
                     revision: Int = 0, title: String = "", preview: String? = nil, model: String? = nil) -> [String: Any] {
  var entry: [String: Any] = ["session": id, "root": root ?? id, "cwd": "/tmp/work", "run": ["state": state],
                              "revision": revision, "title": title, "lastActivity": 1_700_000_000_125 as Int64]
  entry["parent"] = parent
  entry["preview"] = preview
  entry["model"] = model.map { ["provider": "test", "id": $0] }
  return entry
}

private struct FakeDaemonError: Error {
  let description: String
  init(_ description: String) { self.description = description }
}

private func withFakeDaemon(serve: @escaping @Sendable (FakeDaemonListener) throws -> Void,
                            run: (DaemonClient) async throws -> Void) async throws {
  let listener = try FakeDaemonListener()
  defer { listener.close(); listener.removeDirectory() }
  let worker = Task {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
      DispatchQueue.global(qos: .utility).async { continuation.resume(with: Result { try serve(listener) }) }
    }
  }
  let client = DaemonClient(socketPath: listener.path, clientVersion: "test-app")
  do {
    try await run(client)
  } catch {
    await client.disconnect()
    try await worker.value
    throw error
  }
  await client.disconnect()
  try await worker.value
}

private struct FakeDaemonListener: Sendable {
  let path: String
  private let descriptor: Int32
  private let directory: URL

  init(listening: Bool = true) throws {
    let directory = URL(fileURLWithPath: "/tmp/fm-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let path = directory.appending(path: "ipc.sock").path
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    var started = false
    defer {
      if !started {
        if fd >= 0 { Darwin.close(fd) }
        try? FileManager.default.removeItem(at: directory)
      }
    }
    guard fd >= 0 else { throw FakeDaemonError("socket failed") }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
    let length = socklen_t(MemoryLayout<sockaddr_un>.size)
    address.sun_len = UInt8(length)
    let status = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, length) }
    }
    guard status == 0, !listening || Darwin.listen(fd, 2) == 0 else { throw FakeDaemonError("bind or listen failed: \(errno)") }
    self.descriptor = fd
    self.directory = directory
    self.path = path
    started = true
  }

  func accept() throws -> FakeDaemonPeer {
    var watch = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
    guard Darwin.poll(&watch, 1, 5_000) == 1 else { throw FakeDaemonError("No incoming connection") }
    let fd = Darwin.accept(descriptor, nil, nil)
    guard fd >= 0 else { throw FakeDaemonError("accept failed") }
    return FakeDaemonPeer(descriptor: fd)
  }

  func close() { Darwin.close(descriptor) }
  func removeDirectory() { try? FileManager.default.removeItem(at: directory) }
}

private final class FakeDaemonPeer {
  struct Request {
    let id: String
    let operation: String
    let session: String?
    let params: [String: Any]

    func requireParam<T: Equatable>(_ key: String, equals expected: T?) throws {
      guard (params[key] as? T) == expected else { throw FakeDaemonError("Invalid \(key) param for \(operation)") }
    }
  }

  private let descriptor: Int32
  private var received = Data()

  init(descriptor: Int32) {
    self.descriptor = descriptor
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    var noSignal: Int32 = 1
    setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
  }

  deinit { Darwin.close(descriptor) }

  func hello() throws {
    let hello = try request("hello")
    try hello.requireParam("clientVersion", equals: "test-app")
    try hello.requireParam("protocol", equals: 1)
    try hello.requireParam("kind", equals: "headless")
    try hello.requireParam("interactionKinds", equals: [String]())
    try hello.requireParam("target", equals: ["kind": "production"])
    try accept(hello, ["daemonVersion": "test-daemon", "identity": identity,
                       "operations": ["attach", "detach", "sessions.list", "host.subscriptions"]])
  }

  func request(_ operation: String, session: String? = nil) throws -> Request {
    let request = try readRequest()
    guard request.operation == operation, request.session == session else {
      throw FakeDaemonError("Expected \(operation), got \(request.operation)")
    }
    return request
  }

  func readRequest() throws -> Request {
    while received.firstIndex(of: 10) == nil {
      var buffer = [UInt8](repeating: 0, count: 8_192)
      let count = buffer.withUnsafeMutableBytes { Darwin.recv(descriptor, $0.baseAddress, $0.count, 0) }
      guard count > 0 else { throw FakeDaemonError("Missing request: read \(count)") }
      received.append(contentsOf: buffer.prefix(count))
    }
    let newline = received.firstIndex(of: 10)!
    let line = received[..<newline]
    received.removeFirst(line.count + 1)
    guard let body = try JSONSerialization.jsonObject(with: line) as? [String: Any], body["v"] as? Int == 1,
          let id = body["id"] as? String, isUUIDv7(id), let op = body["op"] as? String, let params = body["params"] as? [String: Any] else {
      throw FakeDaemonError("Invalid request")
    }
    return Request(id: id, operation: op, session: body["session"] as? String, params: params)
  }

  func requireEOF() throws {
    var byte: UInt8 = 0
    guard received.isEmpty, Darwin.recv(descriptor, &byte, 1, 0) == 0 else { throw FakeDaemonError("Client did not close the socket") }
  }

  func accept(_ request: Request, _ result: [String: Any], split: Bool = false) throws {
    try send(["v": 1, "re": request.id, "outcome": "accepted", "result": result], split: split)
  }

  func reject(_ request: Request, outcome: String = "rejected") throws {
    try send(["v": 1, "re": request.id, "outcome": outcome, "error": ["code": "busy", "message": "Try again", "retryable": true]])
  }

  func send(_ body: [String: Any], split: Bool = false) throws {
    var data = try JSONSerialization.data(withJSONObject: body)
    data.append(10)
    if split {
      let pivot = data.firstIndex(of: 0xc3).map { $0 + 1 } ?? data.count / 2
      try write(data.prefix(pivot))
      usleep(1_000)
      try write(data.dropFirst(pivot))
    } else {
      try write(data)
    }
  }

  private func write(_ data: Data) throws {
    try data.withUnsafeBytes { bytes in
      var sent = 0
      while sent < bytes.count {
        let count = Darwin.send(descriptor, bytes.baseAddress! + sent, bytes.count - sent, 0)
        guard count > 0 else { throw FakeDaemonError("Could not send reply") }
        sent += count
      }
    }
  }
}
