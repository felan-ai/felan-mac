import Darwin
import Dispatch
import Foundation

final class VoiceSocket: Sendable {
  private let channel: DispatchIO
  private let queue = DispatchQueue(label: "felan.voice.socket")
  let input: AsyncThrowingStream<Data, any Error>

  static func open(path: String) throws -> VoiceSocket? {
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw socketError(errno) }
    var opened = false
    defer { if !opened { Darwin.close(fd) } }

    var enabled: Int32 = 1
    guard fcntl(fd, F_SETFD, FD_CLOEXEC) != -1,
          setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
      throw socketError(errno)
    }

    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = path.utf8CString
    guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
      throw VoiceError.engineUnavailable("Voice control socket path is too long.")
    }
    let length = MemoryLayout<sockaddr_un>.size - MemoryLayout.size(ofValue: address.sun_path) + bytes.count
    address.sun_len = UInt8(length)
    withUnsafeMutableBytes(of: &address.sun_path) { dest in
      bytes.withUnsafeBytes { dest.copyBytes(from: $0) }
    }
    let error = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(length)) == 0 ? 0 : errno
      }
    }
    if error == ENOENT || error == ECONNREFUSED { return nil }
    guard error == 0 else { throw socketError(error) }

    var owner: uid_t = 0
    var group: gid_t = 0
    guard getpeereid(fd, &owner, &group) == 0 else { throw socketError(errno) }
    guard owner == geteuid() else {
      throw VoiceError.engineUnavailable("Voice control socket belongs to another user.")
    }

    opened = true
    return VoiceSocket(fd: fd)
  }

  private static func socketError(_ code: Int32) -> VoiceError {
    .engineUnavailable(String(cString: strerror(code)))
  }

  private init(fd: Int32) {
    channel = DispatchIO(type: .stream, fileDescriptor: fd, queue: queue) { _ in Darwin.close(fd) }
    channel.setLimit(lowWater: 1)
    channel.setLimit(highWater: 16 * 1024)
    let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream(bufferingPolicy: .bufferingOldest(128))
    input = stream
    channel.read(offset: 0, length: Int.max, queue: queue) { done, data, error in
      if let data, !data.isEmpty, case .dropped = continuation.yield(Data(data)) {
        continuation.finish(throwing: VoiceError.protocolError("Too many pending voice control bytes."))
      }
      if error != 0 {
        continuation.finish(throwing: VoiceError.disconnected)
      } else if done {
        continuation.finish()
      }
    }
  }

  nonisolated(nonsending) func write(_ data: Data) async throws {
    let payload = data.withUnsafeBytes { DispatchData(bytes: $0) }
    try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void, any Error>) in
      channel.write(offset: 0, data: payload, queue: queue) { done, _, error in
        guard done else { return }
        if error == 0 { reply.resume() } else { reply.resume(throwing: VoiceError.disconnected) }
      }
    }
  }

  func close() { channel.close(flags: .stop) }

  deinit { close() }
}
