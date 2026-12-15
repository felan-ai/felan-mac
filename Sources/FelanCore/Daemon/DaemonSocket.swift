import Darwin
import Dispatch
import Foundation

struct DaemonSocket: Sendable {
  private let descriptor: Int32
  private let queue: DispatchQueue
  private let source: any DispatchSourceRead
  let chunks: AsyncThrowingStream<Data, any Error>

  init(path: String) throws {
    var address = sockaddr_un()
    let pathBytes = Array(path.utf8CString)
    guard !path.isEmpty, !path.utf8.contains(0), pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
      throw DaemonError.protocolError("Invalid Unix socket path.")
    }
    address.sun_family = sa_family_t(AF_UNIX)
    let length = MemoryLayout<sockaddr_un>.size - MemoryLayout.size(ofValue: address.sun_path) + pathBytes.count
    address.sun_len = UInt8(length)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes.map(UInt8.init(bitPattern:))) }

    let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw DaemonError.disconnected }
    var ready = false
    defer { if !ready { Darwin.close(descriptor) } }
    var noSignal: Int32 = 1
    guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) != -1,
          fcntl(descriptor, F_SETFL, O_NONBLOCK) != -1,
          setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
      throw DaemonError.disconnected
    }
    let status = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(descriptor, $0, socklen_t(length)) }
    }
    if status != 0 {
      if errno == ENOENT || errno == ECONNREFUSED { throw DaemonError.notRunning }
      throw DaemonError.disconnected
    }

    let queue = DispatchQueue(label: "FelanCore.DaemonSocket")
    let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
    let (chunks, output) = AsyncThrowingStream<Data, any Error>.makeStream(bufferingPolicy: .bufferingOldest(512))
    source.setEventHandler { [weak source] in
      var buffer = Data(count: 64 * 1024)
      let count = buffer.withUnsafeMutableBytes { Darwin.recv(descriptor, $0.baseAddress, $0.count, 0) }
      if count < 0 && (errno == EAGAIN || errno == EINTR) { return }
      if count > 0 {
        buffer.count = count
        if case .enqueued = output.yield(buffer) { return }
      }
      output.finish(throwing: DaemonError.disconnected)
      source?.cancel()
    }
    source.setCancelHandler {
      Darwin.close(descriptor)
      output.finish(throwing: DaemonError.disconnected)
    }
    self.descriptor = descriptor
    self.queue = queue
    self.source = source
    self.chunks = chunks
    ready = true
    source.activate()
  }

  func send(_ frame: Data) throws {
    try queue.sync {
      guard !source.isCancelled else { throw DaemonError.disconnected }
      try frame.withUnsafeBytes { bytes in
        guard let start = bytes.baseAddress else { return }
        var sent = 0
        while sent < bytes.count {
          let count = Darwin.send(descriptor, start + sent, bytes.count - sent, 0)
          if count < 0 && errno == EINTR { continue }
          guard count > 0 else { throw DaemonError.disconnected }
          sent += count
        }
      }
    }
  }

  func close() { source.cancel() }
}
