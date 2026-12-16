import AppKit

private struct FormError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private actor FormTransport {
    private(set) var requests = 0
    func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests += 1
        guard let url = request.url, url.host == "api.elevenlabs.io",
              url.lastPathComponent == "JBFqnCBsd6RMkjVDRZzb",
              request.value(forHTTPHeaderField: "xi-api-key") == "MARCADOR_INVALIDO"
        else { throw FormError("Destino inesperado no transporte simulado.") }
        let reply = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                    headerFields: ["Content-Type": "audio/mpeg"])!
        return (syntheticMP3(), reply)
    }
}

@MainActor
private final class FormPlayer: AudioPlaying {
    var plays = 0
    var completion: ((Bool) -> Void)?
    func prepare(_ data: Data, speed: Double, onFinish: @escaping (Bool) -> Void) throws {
        guard data == syntheticMP3() else { throw FormError("Áudio simulado inesperado.") }
        completion = onFinish
    }
    func play() -> Bool { plays += 1; return true }
    func pause() {}
    func stop() {}
}

// Usa a vista do app e seus seletores reais, sem janela, sem executar o app
// e sem vincular o arquivo LiveTransport.swift ao binário de testes.
@MainActor
func runElevenLabsFormTests() async throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let transport = FormTransport()
    let player = FormPlayer()
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/FormTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let reader = Reader(local: LocalSpeech(), service: OpenAISpeech { _ in
        throw FormError("Provedor incorreto.")
    }, player: player, elevenLabs: ElevenLabsSpeech { request in
        try await transport.respond(request)
    }, archive: AudioArchive(directory: directory))
    let form = ReaderView(frame: NSRect(x: 0, y: 0, width: 700, height: 636),
                          appName: "Sky Voice", reader: reader, voices: [])
    defer { form.closeSession() }

    func action(_ control: NSControl) throws {
        guard control.sendAction(control.action, to: control.target)
        else { throw FormError("Falha ao acionar o controle de teste.") }
    }
    func enter(_ value: String, into field: NSTextField) {
        field.stringValue = value
        form.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }
    guard let modes = form.subviews.compactMap({ $0 as? NSSegmentedControl }).first
    else { throw FormError("Seletor de modo ausente.") }
    modes.selectedSegment = 2
    try action(modes)
    guard let voices = form.subviews.compactMap({ $0 as? NSPopUpButton }).first(where: {
        $0.itemTitles.contains("Outra voz por ID…")
    }) else { throw FormError("Seletor de voz ausente.") }
    voices.selectItem(withTitle: "Outra voz por ID…")
    try action(voices)
    let controls = form.subviews + form.subviews.flatMap { $0.subviews }
    guard let key = controls.compactMap({ $0 as? NSSecureTextField }).first,
          let id = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable && !$0.isHidden }),
          let read = controls.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Ler com ElevenLabs" }),
          let erase = controls.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Apagar chave" })
    else { throw FormError("Campos da ElevenLabs ausentes.") }

    let marker = "MARCADOR_INVALIDO"
    let suspect = "sk_" + String(repeating: "0", count: 48)
    let validID = "JBFqnCBsd6RMkjVDRZzb"
    form.editor.string = "Uma frase de teste."
    form.textDidChange(Notification(name: NSText.didChangeNotification, object: form.editor))
    enter(marker, into: key)
    for value in [suspect, "  " + suspect.uppercased() + "  ", marker] {
        enter(value, into: id)
        let warned = form.subviews.compactMap { $0 as? NSTextField }.contains {
            !$0.isHidden && $0.stringValue.contains("parece uma chave") && !$0.stringValue.contains(value)
        }
        guard !read.isEnabled, warned else { throw FormError("O formulário não bloqueou o ID suspeito.") }
        try action(read) // Força o seletor mesmo com o botão desabilitado.
        guard reader.state == .idle else { throw FormError("Uma leitura indevida foi iniciada.") }
    }

    enter(validID, into: id)
    guard read.isEnabled else { throw FormError("ID válido bloqueado.") }
    // Simula clique antes de chegar a notificação do último valor editado.
    id.stringValue = suspect
    try action(read)
    guard reader.state == .idle, !read.isEnabled else { throw FormError("Valor final não validado.") }
    try action(erase)
    guard key.stringValue.isEmpty, id.stringValue.isEmpty else { throw FormError("Limpeza incompleta.") }

    // Chamada direta pelo controlador, contornando a validação da vista.
    reader.readElevenLabs(form.editor.string, voiceID: suspect, model: .multilingual, speed: 1, key: marker)
    for _ in 0..<200 where reader.state == .loading { try await Task.sleep(for: .milliseconds(5)) }
    guard reader.state == .idle, reader.failed, !reader.message.contains(suspect),
          player.plays == 0, await transport.requests == 0
    else { throw FormError("O bloqueio do cliente falhou.") }
    guard !FileManager.default.fileExists(atPath: directory.path) else { throw FormError("Arquivo indevido.") }
    print("ID suspeito bloqueado no formulário e no cliente. Zero requisições, reproduções ou arquivos.")

    enter(validID, into: id)
    enter(validID, into: key) // Mudar só a chave também deve revalidar o ID.
    guard !read.isEnabled else { throw FormError("ID igual à chave aceito.") }
    enter(marker, into: key)
    guard read.isEnabled else { throw FormError("Botão não reabilitado após correção.") }
    try action(read)
    for _ in 0..<200 where reader.state == .loading { try await Task.sleep(for: .milliseconds(5)) }
    guard reader.state == .playing, player.plays == 1, await transport.requests == 1
    else { throw FormError("Um ID legítimo deveria passar exatamente uma vez.") }
    player.completion?(true)
    for _ in 0..<500 where reader.state == .saving { try await Task.sleep(for: .milliseconds(5)) }
    guard let file = reader.savedFile, FileManager.default.fileExists(atPath: file.path),
          controls.compactMap({ $0 as? NSButton }).contains(where: { $0.title == "Mostrar no Finder" && !$0.isHidden }),
          controls.compactMap({ $0 as? NSTextField }).contains(where: { $0.stringValue.contains(file.lastPathComponent) })
    else { throw FormError("Destino do WAV não apareceu no formulário.") }
    print("ID válido aceito. Uma requisição e uma reprodução simuladas, um WAV de teste.")
}
