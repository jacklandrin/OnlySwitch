import Darwin
import Dispatch
import Foundation

final class StreamDeckSocketDescriptor: Sendable {
    let rawValue: Int32

    init?(owning rawValue: Int32) {
        guard rawValue >= 0 else { return nil }
        self.rawValue = rawValue
    }

    deinit {
        Darwin.close(rawValue)
    }

    func makeNonblocking() -> Bool {
        let flags = fcntl(rawValue, F_GETFL)
        return flags >= 0 &&
            fcntl(rawValue, F_SETFL, flags | O_NONBLOCK) == 0 &&
            fcntl(rawValue, F_SETFD, FD_CLOEXEC) == 0
    }

    func readSource() -> any DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: rawValue, queue: .main)
        source.setCancelHandler { [self] in
            // Keep the descriptor open until Dispatch has finished unregistering it.
            withExtendedLifetime(self) {}
        }
        return source
    }
}

final class StreamDeckLocalSocket {
    enum SetupFailure: Error {
        case privateDirectory, address, lock, socket, bind, listen
    }

    let descriptor: StreamDeckSocketDescriptor
    private let path: String
    private let identity: stat
    private let lock: StreamDeckSocketDescriptor

    init(directory: URL, backlog: Int32) throws {
        let directoryPath = directory.path()
        guard Darwin.mkdir(directoryPath, 0o700) == 0 || errno == EEXIST,
              let directoryInfo = Self.info(at: directoryPath),
              Self.isPrivate(directoryInfo, type: S_IFDIR, permissions: 0o700) else {
            throw SetupFailure.privateDirectory
        }

        let socketPath = directory.appendingPathComponent("streamdeck.sock").path()
        let address = try Self.address(for: socketPath)
        let lockPath = directory.appendingPathComponent("streamdeck.lock").path()
        guard let lock = StreamDeckSocketDescriptor(
            owning: Darwin.open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        ) else { throw SetupFailure.lock }
        var lockInfo = stat()
        guard fstat(lock.rawValue, &lockInfo) == 0,
              Self.isPrivate(lockInfo, type: S_IFREG, permissions: 0o600),
              flock(lock.rawValue, LOCK_EX | LOCK_NB) == 0 else {
            throw SetupFailure.lock
        }

        guard let descriptor = StreamDeckSocketDescriptor(owning: Darwin.socket(AF_UNIX, SOCK_STREAM, 0)),
              descriptor.makeNonblocking() else { throw SetupFailure.socket }

        if let existing = Self.info(at: socketPath) {
            guard Self.isOwned(existing, type: S_IFSOCK),
                  let probe = StreamDeckSocketDescriptor(owning: Darwin.socket(AF_UNIX, SOCK_STREAM, 0)),
                  probe.makeNonblocking(),
                  Self.withAddress(address, { Darwin.connect(probe.rawValue, $0, $1) }) == -1,
                  errno == ECONNREFUSED,
                  Self.remove(socketPath, matching: existing) else {
                throw SetupFailure.bind
            }
        }

        guard Self.withAddress(address, { Darwin.bind(descriptor.rawValue, $0, $1) }) == 0 else {
            throw SetupFailure.bind
        }
        guard let identity = Self.info(at: socketPath) else { throw SetupFailure.bind }
        guard Darwin.chmod(socketPath, 0o600) == 0,
              Darwin.listen(descriptor.rawValue, backlog) == 0 else {
            _ = Self.remove(socketPath, matching: identity)
            throw SetupFailure.listen
        }
        self.path = socketPath
        self.identity = identity
        self.lock = lock
        self.descriptor = descriptor
    }

    deinit {
        withExtendedLifetime(lock) {
            _ = Self.remove(path, matching: identity)
        }
    }

    func acceptClient() -> StreamDeckSocketDescriptor? {
        guard let client = StreamDeckSocketDescriptor(
            owning: Darwin.accept(descriptor.rawValue, nil, nil)
        ) else { return nil }

        var user: uid_t = 0
        var group: gid_t = 0
        var enabled: Int32 = 1
        guard getpeereid(client.rawValue, &user, &group) == 0, user == geteuid(),
              client.makeNonblocking(),
              setsockopt(client.rawValue, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            return nil
        }
        return client
    }

    static func address(for path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        let bytes = path.utf8CString
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            throw SetupFailure.address
        }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size - MemoryLayout.size(ofValue: address.sun_path) + bytes.count - 1)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes.map { UInt8(bitPattern: $0) })
        }
        return address
    }

    static func withAddress<T>(
        _ address: sockaddr_un,
        _ perform: (UnsafePointer<sockaddr>, socklen_t) -> T
    ) -> T {
        withUnsafePointer(to: address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                perform($0, socklen_t(address.sun_len))
            }
        }
    }

    private static func info(at path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    private static func isOwned(_ info: stat, type: mode_t) -> Bool {
        info.st_uid == geteuid() && (info.st_mode & S_IFMT) == type
    }

    private static func isPrivate(_ info: stat, type: mode_t, permissions: mode_t) -> Bool {
        isOwned(info, type: type) && (info.st_mode & 0o7777) == permissions
    }

    private static func remove(_ path: String, matching expected: stat) -> Bool {
        guard let actual = info(at: path), actual.st_dev == expected.st_dev,
              actual.st_ino == expected.st_ino else { return false }
        return Darwin.unlink(path) == 0
    }
}
