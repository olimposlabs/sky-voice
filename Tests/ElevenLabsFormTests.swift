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
    func descendants(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(descendants) }
    let controls = descendants(form)
    func visibleLabel(_ includes: String) -> Bool {
        controls.compactMap { $0 as? NSTextField }.contains {
            !$0.isEditable && !$0.isHiddenOrHasHiddenAncestor && $0.stringValue.contains(includes)
        }
    }
    func choose(_ control: NSSegmentedControl, _ segment: Int) throws {
        control.selectedSegment = segment
        try action(control)
    }

    let segments = controls.compactMap { $0 as? NSSegmentedControl }
    guard let modes = segments.first(where: { $0.label(forSegment: 0) == "Neste Mac" }),
          let tabs = segments.first(where: { $0.label(forSegment: 1) == "Configuração" }),
          let key = controls.compactMap({ $0 as? NSSecureTextField }).first,
          let erase = controls.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Apagar chave" })
    else { throw FormError("Abas ou controles da chave ausentes.") }
    form.showSettings()
    guard key.isHiddenOrHasHiddenAncestor, visibleLabel("Vozes locais") else {
        throw FormError("O modo local exibiu um campo de chave.")
    }

    form.editor.string = "Uma frase de teste."
    form.textDidChange(Notification(name: NSText.didChangeNotification, object: form.editor))
    try choose(modes, 1)
    guard !key.isHiddenOrHasHiddenAncestor, key.stringValue.isEmpty else {
        throw FormError("A Configuração da OpenAI não exibiu o campo vazio.")
    }
    enter("MARCADOR_OPENAI_INVALIDO", into: key)
    try choose(tabs, 0)
    guard key.isHiddenOrHasHiddenAncestor, visibleLabel("enviado à OpenAI"), visibleLabel("gerar custos"),
          visibleLabel("gpt-realtime-2.1-mini"), visibleLabel("US$ 20,00"),
          controls.compactMap({ $0 as? NSButton }).contains(where: { $0.title == "Ler com OpenAI" && $0.isEnabled })
    else { throw FormError("A leitura da OpenAI perdeu a chave da sessão ou o aviso.") }

    try choose(modes, 2)
    guard key.isHiddenOrHasHiddenAncestor, key.stringValue.isEmpty,
          visibleLabel("enviado à ElevenLabs"), visibleLabel("consumirá créditos")
    else { throw FormError("A ElevenLabs herdou a chave da OpenAI ou perdeu o aviso.") }
    guard let voices = controls.compactMap({ $0 as? NSPopUpButton }).first(where: {
        $0.itemTitles.contains("Outra voz por ID…")
    }) else { throw FormError("Seletor de voz ausente.") }
    voices.selectItem(withTitle: "Outra voz por ID…")
    try action(voices)
    guard let id = controls.compactMap({ $0 as? NSTextField }).first(where: {
        $0.isEditable && !$0.isHiddenOrHasHiddenAncestor
    }), let read = controls.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Ler com ElevenLabs" })
    else { throw FormError("Campos da ElevenLabs ausentes.") }

    let marker = "MARCADOR_INVALIDO"
    let suspect = "sk_" + String(repeating: "0", count: 48)
    let validID = "JBFqnCBsd6RMkjVDRZzb"
    try choose(tabs, 1)
    enter(marker, into: key)
    guard !key.isHiddenOrHasHiddenAncestor, !read.isEnabled else { throw FormError("Leitura habilitada na Configuração.") }
    try action(read)
    guard reader.state == .idle, await transport.requests == 0 else {
        throw FormError("Configurar uma chave iniciou a leitura.")
    }
    try choose(tabs, 0)
    guard key.isHiddenOrHasHiddenAncestor else { throw FormError("A chave apareceu na aba Leitura.") }
    for value in [suspect, "  " + suspect.uppercased() + "  ", marker] {
        enter(value, into: id)
        guard !read.isEnabled, visibleLabel("parece uma chave"), !visibleLabel(value)
        else { throw FormError("O formulário não bloqueou o ID suspeito.") }
        try action(read) // Força o seletor mesmo com o botão desabilitado.
        guard reader.state == .idle else { throw FormError("Uma leitura indevida foi iniciada.") }
    }

    enter(validID, into: id)
    guard read.isEnabled else { throw FormError("ID válido bloqueado.") }
    // Simula clique antes de chegar a notificação do último valor editado.
    id.stringValue = suspect
    try action(read)
    guard reader.state == .idle, !read.isEnabled else { throw FormError("Valor final não validado.") }
    try choose(tabs, 1)
    try action(erase)
    guard key.stringValue.isEmpty, id.stringValue.isEmpty else { throw FormError("Limpeza incompleta.") }
    try choose(tabs, 0)

    // Chamada direta pelo controlador, contornando a validação da vista.
    reader.readElevenLabs(form.editor.string, voiceID: suspect, model: .multilingual, speed: 1, key: marker)
    for _ in 0..<200 where reader.state == .loading { try await Task.sleep(for: .milliseconds(5)) }
    guard reader.state == .idle, reader.failed, !reader.message.contains(suspect),
          player.plays == 0, await transport.requests == 0
    else { throw FormError("O bloqueio do cliente falhou.") }
    guard !FileManager.default.fileExists(atPath: directory.path) else { throw FormError("Arquivo indevido.") }
    print("ID suspeito bloqueado no formulário e no cliente. Zero requisições, reproduções ou arquivos.")

    enter(validID, into: id)
    try choose(tabs, 1)
    enter(validID, into: key) // Mudar só a chave também deve revalidar o ID.
    try choose(tabs, 0)
    guard !read.isEnabled else { throw FormError("ID igual à chave aceito.") }
    try choose(tabs, 1)
    enter(marker, into: key)
    try choose(tabs, 0)
    guard read.isEnabled else { throw FormError("Botão não reabilitado após correção.") }

    let ordinaryText = form.editor.string
    form.editor.string = "Exemplo " + marker + "."
    form.textDidChange(Notification(name: NSText.didChangeNotification, object: form.editor))
    try action(read)
    guard reader.state == .idle, reader.failed, !reader.message.contains(marker),
          player.plays == 0, await transport.requests == 0 else {
        throw FormError("O formulário permitiu síntese com chave no texto.")
    }
    form.editor.string = ordinaryText
    form.textDidChange(Notification(name: NSText.didChangeNotification, object: form.editor))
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
    try choose(tabs, 1)
    form.closeSession()
    guard key.stringValue.isEmpty else { throw FormError("A sessão encerrada manteve a chave.") }
    print("Configuração e avisos nos três modos, retenção entre abas, remoção e isolamento de chaves OK.")
    print("ID válido aceito. Uma requisição e uma reprodução simuladas, um WAV de teste.")
}
