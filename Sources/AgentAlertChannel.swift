import Darwin
import Dispatch
import Foundation

struct AgentAlertChannel: Sendable {
    fileprivate static let socketName = "alerts.sock"
    private static let maxPacketBytes = 512
    let directory: URL

    static func forCurrentUser() -> Self? {
        // O caminho precisa ser o mesmo no Finder e em shells que alteram TMPDIR.
        let size = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, size) == size else { return nil }
        let root = URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
        return Self(directory: root.appendingPathComponent("local.skyvoice.mac", isDirectory: true))
    }

    @discardableResult
    func send(_ alert: AgentAlert) -> Bool {
        guard alert.isValid, let packet = try? JSONEncoder().encode(alert), packet.count <= Self.maxPacketBytes,
              let folder = try? openDirectory(create: false) else { return false }
        defer { close(folder) }
        guard let receiver = Self.socketInfo(in: folder), receiver.st_mode & S_IFMT == S_IFSOCK,
              receiver.st_uid == geteuid() else { return false }
        guard let descriptor = try? Self.makeSocket() else { return false }
        defer { close(descriptor) }
        let sent = try? withAddress { address, length in
            packet.withUnsafeBytes { sendto(descriptor, $0.baseAddress, $0.count, 0, address, length) }
        }
        return sent == packet.count
    }

    @MainActor
    func listen(_ onAlert: @escaping @MainActor (AgentAlert) -> Void) throws -> AgentAlertListener {
        let folder = try openDirectory(create: true)
        do {
            guard flock(folder, LOCK_EX | LOCK_NB) == 0 else { throw Failure.inUse }
            let descriptor = try Self.makeSocket()
            do {
                try removeStaleSocket(in: folder, probe: descriptor)
                guard try withAddress({ bind(descriptor, $0, $1) }) == 0,
                      let identity = Self.socketInfo(in: folder) else { throw Failure.unavailable }
                let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
                source.setEventHandler {
                    MainActor.assumeIsolated { Self.receiveAvailable(descriptor, onAlert: onAlert) }
                }
                source.setCancelHandler { close(descriptor) }
                source.resume()
                return AgentAlertListener(folder: folder, identity: identity, source: source)
            } catch {
                close(descriptor)
                throw error
            }
        } catch {
            close(folder)
            throw error
        }
    }

    private func removeStaleSocket(in folder: Int32, probe: Int32) throws {
        guard let existing = Self.socketInfo(in: folder) else { return }
        guard existing.st_mode & S_IFMT == S_IFSOCK, existing.st_uid == geteuid() else { throw Failure.unavailable }
        // O bloqueio protege outros ouvintes do Sky Voice. A sondagem também preserva um socket ativo sem esse bloqueio.
        let result = try withAddress { address, length in
            connect(probe, address, length) == 0 ? 0 : errno
        }
        if result == 0 { throw Failure.inUse }
        guard result == ECONNREFUSED,
              let named = Self.socketInfo(in: folder), named.st_dev == existing.st_dev, named.st_ino == existing.st_ino,
              unlinkat(folder, Self.socketName, 0) == 0 else { throw Failure.unavailable }
    }

    enum Failure: LocalizedError {
        case inUse, unavailable

        var errorDescription: String? {
            switch self {
            case .inUse: return "Outra instância já está com os avisos ativados."
            case .unavailable: return "O canal local de avisos não pôde ser aberto."
            }
        }
    }

    private static func makeSocket() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_DGRAM, 0)
        guard descriptor >= 0 else { throw Failure.unavailable }
        guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0, fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else {
            close(descriptor)
            throw Failure.unavailable
        }
        return descriptor
    }

    private func openDirectory(create: Bool) throws -> Int32 {
        if create, mkdir(directory.path, 0o700) != 0, errno != EEXIST { throw Failure.unavailable }
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw Failure.unavailable }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              AudioArchive.hasNoAllowACL(descriptor) else {
            close(descriptor)
            throw Failure.unavailable
        }
        return descriptor
    }

    fileprivate static func socketInfo(in folder: Int32) -> stat? {
        var info = stat()
        guard fstatat(folder, socketName, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        return info
    }

    private func withAddress<T>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
        var address = sockaddr_un()
        let path = directory.appendingPathComponent(Self.socketName).path.utf8CString
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw Failure.unavailable }
        address.sun_family = sa_family_t(AF_UNIX)
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(length)
        withUnsafeMutableBytes(of: &address.sun_path) { target in
            path.withUnsafeBufferPointer { target.copyBytes(from: UnsafeRawBufferPointer($0)) }
        }
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, length) }
        }
    }

    @MainActor
    private static func receiveAvailable(_ descriptor: Int32, onAlert: (AgentAlert) -> Void) {
        var packet = [UInt8](repeating: 0, count: maxPacketBytes + 1)
        let decoder = JSONDecoder()
        for _ in 0..<16 {
            let count = packet.withUnsafeMutableBytes { recv(descriptor, $0.baseAddress, $0.count, 0) }
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { return }
            if (1...maxPacketBytes).contains(count),
               let alert = try? decoder.decode(AgentAlert.self, from: Data(packet.prefix(count))), alert.isValid {
                onAlert(alert)
            }
        }
    }
}

/// Mantém o diretório bloqueado apenas enquanto a instância recebe eventos.
final class AgentAlertListener {
    private let folder: Int32
    private let identity: stat
    private let source: DispatchSourceRead

    fileprivate init(folder: Int32, identity: stat, source: DispatchSourceRead) {
        self.folder = folder
        self.identity = identity
        self.source = source
    }

    deinit {
        source.cancel()
        if let named = AgentAlertChannel.socketInfo(in: folder),
           named.st_dev == identity.st_dev, named.st_ino == identity.st_ino {
            _ = unlinkat(folder, AgentAlertChannel.socketName, 0)
        }
        close(folder)
    }
}
