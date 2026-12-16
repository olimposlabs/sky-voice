import Darwin
import Foundation

// A gravação recebe apenas som. Nenhuma chave, texto, transcrição ou opção de voz.
struct Recording: Sendable {
    enum Source: Sendable { case local, openAI, elevenLabs }
    static let maxBufferedBytes = 256 * 1024 * 1024
    let source: Source
    let parts: [Data]
}

struct AudioArchive: Sendable {
    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Skydive/Sky Voice", isDirectory: true)
    }

    let directory: URL
    private let nextID: @Sendable () -> UUID

    init(directory: URL, nextID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.directory = directory
        self.nextID = nextID
    }

    enum Failure: LocalizedError {
        case invalidAudio, permission, noSpace, write, collision, tooLarge

        var errorDescription: String? {
            switch self {
            case .invalidAudio: return "Não foi possível montar o áudio completo."
            case .permission: return "Verifique a permissão de gravação na pasta de destino."
            case .noSpace: return "Libere espaço em disco para gravar o áudio."
            case .write: return "Confira a pasta de destino e a permissão de gravação."
            case .collision: return "Não foi possível reservar um nome de arquivo livre."
            case .tooLarge: return "Áudio longo demais para um único arquivo. Divida o texto."
            }
        }
    }

    // Só entra aqui após a confirmação do último trecho. O trabalho de disco
    // e a conversão dos MP3 ocorrem fora da thread da interface.
    func save(_ recording: Recording) async throws -> URL {
        try Task.checkCancellation()
        guard !recording.parts.isEmpty else { throw Failure.invalidAudio }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                   attributes: [.posixPermissions: 0o700])
            let staging = directory.appendingPathComponent(".sky-voice-\(UUID().uuidString).tmp")
            let fd = open(staging.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw Self.fileError(errno) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var installed = false
            defer {
                if !installed {
                    try? handle.close()
                    try? FileManager.default.removeItem(at: staging)
                }
            }
            try write(recording, to: handle)
            try handle.synchronize()
            try handle.close()
            // Renomeação exclusiva no mesmo diretório. Nem um arquivo criado
            // entre a escolha do nome e a renomeação pode ser sobrescrito.
            for _ in 0..<8 {
                let url = directory.appendingPathComponent("Sky Voice - \(nextID().uuidString).wav")
                try Task.checkCancellation()
                if renamex_np(staging.path, url.path, UInt32(RENAME_EXCL)) == 0 {
                    installed = true
                    return url
                }
                let code = errno
                if code != EEXIST { throw Self.fileError(code) }
            }
            throw Failure.collision
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as Failure {
            throw failure
        } catch {
            let cause = error as NSError
            if cause.domain == NSCocoaErrorDomain {
                if cause.code == NSFileWriteOutOfSpaceError { throw Failure.noSpace }
                if cause.code == NSFileWriteNoPermissionError { throw Failure.permission }
            }
            if cause.domain == NSPOSIXErrorDomain { throw Self.fileError(Int32(cause.code)) }
            throw Failure.write
        }
    }

    private static func fileError(_ code: Int32) -> Failure {
        switch code {
        case EACCES, EPERM, EROFS: return .permission
        case ENOSPC, EDQUOT: return .noSpace
        default: return .write
        }
    }

    private func write(_ recording: Recording, to handle: FileHandle) throws {
        var bytes = 0
        var rate: Int?
        try handle.write(contentsOf: Data(count: 44))
        for part in recording.parts {
            try Task.checkCancellation()
            let samples: Data
            let partRate: Int
            switch recording.source {
            case .elevenLabs:
                // A decodificação de cada MP3 elimina cabeçalhos e etiquetas ID3.
                do {
                    samples = try MP3Decoder.decode(part)
                } catch MP3Decoder.Failure.tooLarge {
                    throw Failure.tooLarge
                } catch MP3Decoder.Failure.invalidAudio {
                    throw Failure.invalidAudio
                }
                partRate = 44_100
            case .local, .openAI:
                guard let hz = try? PCM.checkedRate(part),
                      recording.source != .openAI || hz == 24_000 else { throw Failure.invalidAudio }
                samples = part.dropFirst(44)
                partRate = hz
            }
            guard !samples.isEmpty, samples.count.isMultiple(of: 2), rate == nil || rate == partRate
            else { throw Failure.invalidAudio }
            rate = partRate
            guard samples.count <= Int(UInt32.max) - 36 - bytes else { throw Failure.tooLarge }
            try handle.write(contentsOf: samples)
            bytes += samples.count
        }
        guard let rate else { throw Failure.invalidAudio }
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: PCM.header(bytes: bytes, sampleRate: rate))
    }
}
