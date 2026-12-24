import Darwin
import Dispatch
import Foundation

@MainActor
final class StreamDeckConnection {
    private static let frameLimit = 1_024

    private let descriptor: StreamDeckSocketDescriptor
    private let timeLimit: DispatchTimeInterval
    private let request: @MainActor (Data?) -> Void
    private let close: @MainActor () -> Void

    private var readSource: (any DispatchSourceRead)?
    private var writeSource: (any DispatchSourceWrite)?
    private var timeout: (any DispatchSourceTimer)?
    private var received = Data()
    private var pendingResponse = Data()

    init(
        descriptor: StreamDeckSocketDescriptor,
        timeLimit: DispatchTimeInterval = .seconds(5),
        request: @escaping @MainActor (Data?) -> Void,
        close: @escaping @MainActor () -> Void
    ) {
        self.descriptor = descriptor
        self.timeLimit = timeLimit
        self.request = request
        self.close = close
    }

    func start() {
        let source = descriptor.readSource()
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.read() }
        }
        readSource = source
        source.activate()

        let timeout = DispatchSource.makeTimerSource(queue: .main)
        timeout.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.close() }
        }
        timeout.schedule(deadline: .now() + timeLimit)
        self.timeout = timeout
        timeout.activate()
    }

    func stop() {
        readSource?.cancel()
        readSource = nil
        writeSource?.cancel()
        writeSource = nil
        timeout?.cancel()
        timeout = nil
    }

    func send(_ response: Data) {
        pendingResponse = response
        let source = DispatchSource.makeWriteSource(fileDescriptor: descriptor.rawValue, queue: .main)
        source.setCancelHandler { [descriptor] in
            withExtendedLifetime(descriptor) {}
        }
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.write() }
        }
        writeSource = source
        source.activate()
    }

    private func read() {
        guard readSource != nil else { return }
        var bytes = [UInt8](repeating: 0, count: Self.frameLimit + 1)
        let count = bytes.withUnsafeMutableBytes { buffer in
            Darwin.recv(descriptor.rawValue, buffer.baseAddress, buffer.count, 0)
        }
        guard count > 0 else {
            if count == 0 {
                if received.isEmpty {
                    close()
                } else {
                    finish(nil)
                }
            } else if errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                close()
            }
            return
        }
        received.append(contentsOf: bytes.prefix(count))
        if let newline = received.firstIndex(of: 0x0A) {
            guard newline == received.count - 1, newline <= Self.frameLimit else {
                finish(nil)
                return
            }
            finish(Data(received[..<newline]))
        } else if received.count > Self.frameLimit {
            finish(nil)
        }
    }

    private func finish(_ frame: Data?) {
        readSource?.cancel()
        readSource = nil
        received.removeAll()
        request(frame)
    }

    private func write() {
        guard writeSource != nil else { return }
        let count = pendingResponse.withUnsafeBytes { buffer in
            Darwin.send(descriptor.rawValue, buffer.baseAddress, buffer.count, 0)
        }
        if count > 0 {
            pendingResponse.removeFirst(count)
            if pendingResponse.isEmpty {
                close()
            }
        } else if count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) {
            close()
        }
    }
}
