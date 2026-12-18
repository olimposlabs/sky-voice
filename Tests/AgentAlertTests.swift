import Darwin
import Foundation

@MainActor
private final class AlertTestSpeaker: LocalReading {
    private(set) var announcements: [String] = []
    private(set) var paused = false
    var completion: ((Result<Data, Error>) -> Void)?

    func speak(text: String, voiceID: String, speed: Double, onProgress: @escaping (NSRange) -> Void,
               onFinish: @escaping (Result<Data, Error>) -> Void) {
        precondition(completion == nil && voiceID == "voz-de-teste" && speed == 1)
        announcements.append(text)
        completion = onFinish
    }

    func pause() -> Bool { paused = true; return true }
    func resume() -> Bool { paused = false; return true }
    func stop() { completion = nil; paused = false }

    func finish(_ wav: Data) {
        let callback = completion
        stop()
        callback?(.success(wav))
    }
}

@MainActor
private func waitForAlert(_ description: String, until condition: () -> Bool) async throws {
    let limit = ContinuousClock.now.advanced(by: .seconds(2))
    while !condition() {
        guard ContinuousClock.now < limit else {
            throw NSError(domain: "Avisos", code: 1, userInfo: [NSLocalizedDescriptionKey: description])
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}

private func bindTestDatagram(_ path: URL) throws -> Int32 {
    var address = sockaddr_un()
    let bytes = path.path.utf8CString
    guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
    address.sun_family = sa_family_t(AF_UNIX)
    let length = socklen_t(MemoryLayout<sockaddr_un>.size)
    address.sun_len = UInt8(length)
    withUnsafeMutableBytes(of: &address.sun_path) { buffer in
        bytes.withUnsafeBufferPointer { buffer.copyBytes(from: UnsafeRawBufferPointer($0)) }
    }
    let descriptor = socket(AF_UNIX, SOCK_DGRAM, 0)
    guard descriptor >= 0 else { throw POSIXError(.EIO) }
    let bound = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, length) }
    }
    guard bound == 0 else {
        close(descriptor)
        throw POSIXError(.EIO)
    }
    return descriptor
}

@MainActor
func runAgentAlertTests() async throws {
    var temporary = Array("/tmp/sky-alert-test.XXXXXX".utf8CString)
    guard mkdtemp(&temporary) != nil else { throw POSIXError(.EIO) }
    let files = FileManager.default
    let root = URL(fileURLWithPath: String(cString: temporary), isDirectory: true)
    let directory = root.appendingPathComponent("runtime", isDirectory: true)
    let archive = root.appendingPathComponent("wav", isDirectory: true)
    let channel = AgentAlertChannel(directory: directory)
    defer { try? files.removeItem(at: root) }

    let claudeStop = #"{"hook_event_name":"Stop","session_id":"claude-teste","cwd":"/privado","last_assistant_message":"CONTEUDO_PRIVADO_SINTETICO"}"#
    let claudePermission = #"{"hook_event_name":"PermissionRequest","session_id":"claude-teste","tool_input":{"command":"COMANDO_SINTETICO"}}"#
    let codexStop = #"{"hook_event_name":"Stop","session_id":"codex-teste","turn_id":"turno-teste"}"#
    let codexPermission = #"{"hook_event_name":"PermissionRequest","session_id":"codex-teste","turn_id":"turno-teste"}"#
    let notification = #"{"hook_event_name":"Notification","session_id":"claude-teste","notification_type":"agent_needs_input"}"#
    let stop = AgentAlert(hookJSON: claudeStop, agent: .claude, project: "Integração")!
    let permission = AgentAlert(hookJSON: claudePermission, agent: .claude, project: "Integração")!
    let codex = AgentAlert(hookJSON: codexStop, agent: .codex, project: "Piloto")!
    precondition(stop.kind == .finished && permission.kind == .attention && codex.key.occurrence != nil)
    precondition(AgentAlert(hookJSON: codexPermission, agent: .codex, project: nil)?.kind == .attention)
    precondition(AgentAlert(hookJSON: notification, agent: .claude, project: nil)?.kind == .attention)
    precondition(AgentAlert(hookJSON: notification, agent: .codex, project: nil) == nil)
    precondition(AgentAlert(hookJSON: notification.replacingOccurrences(of: "agent_needs_input", with: "idle_prompt"),
                            agent: .claude, project: nil) == nil)
    let packet = try String(decoding: JSONEncoder().encode(stop), as: UTF8.self)
    precondition(["CONTEUDO_PRIVADO_SINTETICO", "claude-teste", "/privado"].allSatisfy { !packet.contains($0) })
    precondition(!channel.send(stop) && !files.fileExists(atPath: directory.path))

    let unrelated = root.appendingPathComponent("outro", isDirectory: true)
    try files.createDirectory(at: unrelated, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try files.createSymbolicLink(at: directory, withDestinationURL: unrelated)
    do {
        _ = try channel.listen { _ in preconditionFailure("Diretório redirecionado aceito") }
        preconditionFailure("Diretório redirecionado aceito")
    } catch AgentAlertChannel.Failure.unavailable {}
    try files.removeItem(at: directory)

    try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let occupied = directory.appendingPathComponent("alerts.sock")
    try Data([1]).write(to: occupied)
    do {
        _ = try channel.listen { _ in preconditionFailure("Canal ocupado aceito") }
        preconditionFailure("Canal ocupado aceito")
    } catch AgentAlertChannel.Failure.unavailable {}
    let untouched = try Data(contentsOf: occupied)
    precondition(untouched == Data([1]) && !channel.send(stop))
    try files.removeItem(at: occupied)

    do {
        let live = try bindTestDatagram(occupied)
        defer { close(live) }
        do {
            _ = try channel.listen { _ in }
            throw NSError(domain: "Avisos", code: 2, userInfo: [NSLocalizedDescriptionKey: "O canal substituiu um socket ainda ativo."])
        } catch AgentAlertChannel.Failure.inUse {}
        precondition(channel.send(stop))
    }

    // O socket permanece no disco depois de fechar o descritor, sem um ouvinte.
    var received: [AgentAlert] = []
    var listener: AgentAlertListener? = try channel.listen { received.append($0) }
    defer { listener = nil }
    do {
        _ = try channel.listen { _ in preconditionFailure("Segundo ouvinte aceito") }
        preconditionFailure("Segundo ouvinte aceito")
    } catch AgentAlertChannel.Failure.inUse {}

    let openAI = OpenAISpeech { _ in preconditionFailure("Avisos não devem chamar a OpenAI") }
    let eleven = ElevenLabsSpeech { _ in preconditionFailure("Avisos não devem chamar a ElevenLabs") }
    let command = SkyVoiceCLI(openAI: openAI, elevenLabs: eleven,
                              localVoices: { preconditionFailure("A CLI não deve consultar vozes para um aviso") },
                              renderLocal: { _, _, _ in preconditionFailure("A CLI não deve sintetizar avisos") },
                              destination: archive,
                              deliverAlert: { precondition(channel.send($0)) })

    func invoke(_ args: [String], input: String) async throws -> (Int32, String, String) {
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        let result = await command.run(args, stdin: stdin.fileHandleForReading,
                                       stdout: stdout.fileHandleForWriting, stderr: stderr.fileHandleForWriting)
        try stdout.fileHandleForWriting.close()
        try stderr.fileHandleForWriting.close()
        return (result, String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    let claudeReceipt = try await invoke(["alert", "--agent", "claude", "--project", "Integração"], input: claudeStop)
    precondition(claudeReceipt == (0, "", ""))
    let receipt = try await invoke(["alert", "--agent", "codex"], input: codexStop)
    precondition(receipt == (0, "{}\n", ""))
    let ignored = try await invoke(["alert", "--agent", "codex"], input: "json inválido")
    precondition(ignored == receipt)
    let pendingInput = Pipe(), interruptedOutput = Pipe(), interruptedErrors = Pipe()
    let pendingAlert = Task {
        await command.run(["alert", "--agent", "codex"], stdin: pendingInput.fileHandleForReading,
                          stdout: interruptedOutput.fileHandleForWriting, stderr: interruptedErrors.fileHandleForWriting)
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(50)) { pendingAlert.cancel() }
    let interrupted = await pendingAlert.value
    try pendingInput.fileHandleForWriting.close()
    try interruptedOutput.fileHandleForWriting.close()
    try interruptedErrors.fileHandleForWriting.close()
    precondition(interrupted == 130 && interruptedOutput.fileHandleForReading.readDataToEndOfFile().isEmpty)
    let interruptMessage = String(decoding: interruptedErrors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    precondition(interruptMessage.contains("Operação interrompida"))
    let invalid = try await invoke(["alert", "--agent", "claude", "--project", "/caminho-privado"], input: claudeStop)
    precondition(invalid.0 == 2 && invalid.1.isEmpty && !invalid.2.contains("/caminho-privado"))
    try await waitForAlert("Os eventos de teste não chegaram ao socket temporário.") { received.count >= 2 }
    precondition(received.count == 2 && received[0].key == stop.key && received[1].key == codex.key)
    precondition(listener != nil && !files.fileExists(atPath: archive.path))
    listener = nil
    precondition(!channel.send(stop) && (try? files.contentsOfDirectory(atPath: directory.path).isEmpty) == true)
    listener = try channel.listen { _ in }
    precondition(listener != nil && channel.send(stop))
    listener = nil
    precondition(!channel.send(stop))

    let speaker = AlertTestSpeaker()
    let player = AgentAlertPlayback(speaker: speaker, voiceID: "voz-de-teste", readerIdle: false, batchDelay: .milliseconds(10))
    player.enqueue(stop)
    player.enqueue(stop)
    player.enqueue(codex)
    player.enqueue(permission)
    precondition(speaker.announcements.isEmpty && player.lastAudio == nil)
    player.setReaderIdle(true)
    precondition(speaker.announcements == ["Claude Code pediu sua atenção em Integração."])
    player.setReaderIdle(false)
    precondition(speaker.paused)
    player.setReaderIdle(true)
    precondition(!speaker.paused)
    let wav = try PCM.wav(Data([1, 2, 3, 4]), sampleRate: 22_050)
    speaker.finish(wav)
    try await waitForAlert("As conclusões não foram agrupadas.") { speaker.announcements.count == 2 }
    precondition(speaker.announcements.last == "2 respostas ficaram prontas. Projetos: Integração, Piloto.")
    let late = speaker.completion
    player.silence()
    late?(.success(Data([0])))
    precondition(player.lastAudio == wav && !player.hasPendingAudio && !files.fileExists(atPath: archive.path))

    let reader = Reader(local: speaker, service: openAI, player: AudioPlayer(), elevenLabs: eleven,
                        archive: AudioArchive(directory: archive))
    reader.saveAgentAlert(wav)
    try await waitForAlert("O aviso solicitado não foi salvo.") { reader.state == .idle }
    guard let file = reader.savedFile else { preconditionFailure(reader.message) }
    let saved = try Data(contentsOf: file)
    let attributes = try files.attributesOfItem(atPath: file.path)
    precondition(saved == wav && attributes[.posixPermissions] as? Int == 0o600)
}
