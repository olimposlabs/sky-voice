import Foundation

func runArchiveSecurityTests() async throws {
    let files = FileManager.default
    let root = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
        .appendingPathComponent(".build/ArchiveSecurityTests-\(UUID().uuidString)")
    try files.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: root) }

    let samples = Data([1, 2, 3, 4])
    let recording = Recording(source: .local, parts: [try PCM.wav(samples)])

    func makeDirectory(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return url
    }
    func empty(_ directory: URL) throws {
        let entries = try files.contentsOfDirectory(atPath: directory.path)
        precondition(entries.isEmpty)
    }
    func reject(_ archive: AudioArchive) async throws {
        do {
            _ = try await archive.save(recording)
            preconditionFailure("A gravação deveria recusar o destino.")
        } catch is AudioArchive.Failure {}
    }

    let real = try makeDirectory("destino")
    let link = root.appendingPathComponent("link")
    try files.createSymbolicLink(at: link, withDestinationURL: real)
    try await reject(AudioArchive(directory: link))
    try empty(real)

    let shared = try makeDirectory("compartilhada")
    try files.setAttributes([.posixPermissions: 0o770], ofItemAtPath: shared.path)
    try await reject(AudioArchive(directory: shared))
    try empty(shared)

    func addACL(_ rule: String, to destination: URL) throws {
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["+a", rule, destination.path]
        try chmod.run()
        chmod.waitUntilExit()
        precondition(chmod.terminationStatus == 0)
    }
    let sharedACL = try makeDirectory("acl-compartilhada")
    try addACL("everyone allow list,search,file_inherit", to: sharedACL)
    try await reject(AudioArchive(directory: sharedACL))
    try empty(sharedACL)

    let normalACL = try makeDirectory("acl-restritiva")
    try addACL("everyone deny delete", to: normalACL)
    let output = try await AudioArchive(directory: normalACL).save(recording)
    let savedBytes = try Data(contentsOf: output)
    let permissions = try files.attributesOfItem(atPath: output.path)[.posixPermissions] as? Int
    precondition(savedBytes.dropFirst(44) == samples && permissions == 0o600)
    // Retire apenas a ACL da pasta de teste antes da limpeza.
    let clear = Process()
    clear.executableURL = URL(fileURLWithPath: "/bin/chmod")
    clear.arguments = ["-N", normalACL.path]
    try clear.run()
    clear.waitUntilExit()
    precondition(clear.terminationStatus == 0)

    let moving = try makeDirectory("pasta-original")
    let moved = root.appendingPathComponent("pasta-movida")
    let unavailable = AudioArchive(directory: moving) {
        do {
            try FileManager.default.moveItem(at: moving, to: moved)
            try FileManager.default.createDirectory(at: moving, withIntermediateDirectories: false)
        } catch {
            preconditionFailure("Falha ao mover a pasta de teste.")
        }
        return UUID()
    }
    try await reject(unavailable)
    try empty(moving)
    try empty(moved)
}
