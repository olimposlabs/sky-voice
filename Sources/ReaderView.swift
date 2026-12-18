import AppKit

@MainActor
private final class Card: NSView {
    var warning = false
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        (warning ? NSColor.systemOrange.withAlphaComponent(0.085) : .textBackgroundColor).setFill()
        path.fill()
        (warning ? NSColor.systemOrange.withAlphaComponent(0.32) : .separatorColor).setStroke()
        path.stroke()
    }
}

private final class Page: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class ReaderView: NSView, NSTextViewDelegate, NSTextFieldDelegate {
    override var isFlipped: Bool { true }

    private enum Mode: Int { case local, openAI, elevenLabs }

    private let reader: Reader
    private let voices: [LocalVoice]
    private var mode: Mode = .local
    private var localIndex = 0
    private var openAIIndex = 0
    private var elevenIndex = 0
    private var standardSpeed = 1.0
    private var elevenSpeed = 1.0
    private var online: Bool { mode != .local }
    private var customVoice: Bool { mode == .elevenLabs && elevenIndex == ElevenLabsSpeech.voices.count }
    private var elevenVoiceID: String {
        if customVoice { return voiceID.currentEditor()?.string ?? voiceID.stringValue }
        return ElevenLabsSpeech.voices[elevenIndex].id
    }
    private var enteredKey: String { keyField.currentEditor()?.string ?? keyField.stringValue }
    private var voiceIDProblem: ElevenLabsSpeech.Failure? {
        guard mode == .elevenLabs else { return nil }
        return ElevenLabsSpeech.voiceIDProblem(elevenVoiceID, key: enteredKey)
    }
    private var highlight: NSRange?
    private var hasText = false

    private let logo = NSImageView()
    private let heading: NSTextField
    private let subtitle = NSTextField(labelWithString: "")
    private let source = NSSegmentedControl(labels: ["Neste Mac", "API da OpenAI", "ElevenLabs"],
                                            trackingMode: .selectOne, target: nil, action: nil)
    private let tabs = NSSegmentedControl(labels: ["Leitura", "Configuração"],
                                          trackingMode: .selectOne, target: nil, action: nil)
    private let readingPage = Page()
    private let settingsPage = Page()
    private let settingsCard = Card()
    private let settingsTitle = NSTextField(labelWithString: "")
    private let settingsNote = NSTextField(wrappingLabelWithString: "")
    private let notice = Card()
    private let warningIcon = NSImageView()
    private let warning = NSTextField(wrappingLabelWithString: "")
    private let keyField = NSSecureTextField()
    private let forgetButton = NSButton()
    private let paper = Card()
    private let editorLabel = NSTextField(labelWithString: "Texto")
    private let counter = NSTextField(labelWithString: "")
    private let pasteButton = NSButton()
    private let clearButton = NSButton()
    private let divider = NSBox()
    private let hint = NSTextField(labelWithString: "Cole ou digite o texto que deseja ouvir…")
    private let scroll = NSTextView.scrollableTextView()
    var editor: NSTextView { scroll.documentView as! NSTextView }
    private let voiceLabel = NSTextField(labelWithString: "Voz")
    private let voiceMenu = NSPopUpButton()
    private let voiceIDLabel = NSTextField(labelWithString: "ID da voz")
    private let voiceID = NSTextField()
    private let modelLabel = NSTextField(labelWithString: "Modelo")
    private let modelMenu = NSPopUpButton()
    private let speedLabel = NSTextField(labelWithString: "Velocidade")
    private let speedValue = NSButton()
    private let speed = NSSlider(value: 1, minValue: 0.5, maxValue: 2, target: nil, action: nil)
    private let bottomLine = NSBox()
    private let statusIcon = NSImageView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let readButton = NSButton()
    private let pauseButton = NSButton()
    private let stopButton = NSButton()
    private let location = NSTextField(labelWithString: "")
    private let revealButton = NSButton()

    init(frame: NSRect, appName: String, reader: Reader, voices: [LocalVoice]) {
        self.heading = NSTextField(labelWithString: appName)
        self.reader = reader
        self.voices = voices
        super.init(frame: frame)
        [logo, heading, subtitle, source, tabs, readingPage, settingsPage].forEach(addSubview)
        [notice, paper, voiceLabel, voiceMenu, voiceIDLabel, voiceID, modelLabel, modelMenu,
         speedLabel, speedValue, speed, bottomLine, statusIcon, status, stopButton,
         pauseButton, readButton, location, revealButton].forEach(readingPage.addSubview)
        [warningIcon, warning].forEach(notice.addSubview)
        settingsPage.addSubview(settingsCard)
        [settingsTitle, settingsNote, keyField, forgetButton].forEach(settingsCard.addSubview)
        [editorLabel, counter, pasteButton, clearButton, divider, hint, scroll].forEach(paper.addSubview)

        logo.image = symbol("waveform.circle.fill")
        logo.imageScaling = .scaleProportionallyUpOrDown
        logo.contentTintColor = .controlAccentColor
        heading.font = .systemFont(ofSize: 23, weight: .bold)
        subtitle.font = .systemFont(ofSize: 13)
        subtitle.textColor = .secondaryLabelColor
        source.controlSize = .large
        source.selectedSegment = 0
        source.target = self
        source.action = #selector(switchMode)
        source.setAccessibilityLabel("Origem da voz")
        source.setToolTip("Vozes em português instaladas neste Mac", forSegment: 0)
        source.setToolTip("Vozes geradas por IA com sua chave da OpenAI", forSegment: 1)
        source.setToolTip("Vozes geradas por IA com sua chave da ElevenLabs", forSegment: 2)
        tabs.selectedSegment = 0
        tabs.controlSize = .large
        tabs.target = self
        tabs.action = #selector(switchTab)
        tabs.setAccessibilityLabel("Abas do Sky Voice")
        settingsPage.isHidden = true

        notice.warning = true
        warningIcon.image = symbol("exclamationmark.triangle.fill")
        warningIcon.contentTintColor = .systemOrange
        warning.font = .systemFont(ofSize: 13, weight: .medium)
        settingsTitle.font = .systemFont(ofSize: 16, weight: .semibold)
        settingsNote.font = .systemFont(ofSize: 13)
        settingsNote.textColor = .secondaryLabelColor
        keyField.cell?.allowsUndo = false
        keyField.toolTip = "A chave é apagada ao trocar de modo ou encerrar a sessão."
        keyField.controlSize = .large
        keyField.delegate = self
        configure(forgetButton, "Apagar chave", "xmark.circle", #selector(forgetKey))
        configure(pasteButton, "Colar", "doc.on.clipboard", #selector(pasteText))
        configure(clearButton, "Limpar", "trash", #selector(clearText))
        pasteButton.toolTip = "Colar na posição do cursor ou substituir a seleção"
        clearButton.toolTip = "Limpar todo o texto"
        divider.boxType = .separator
        bottomLine.boxType = .separator
        for label in [voiceLabel, voiceIDLabel, modelLabel, speedLabel, editorLabel] {
            label.font = .systemFont(ofSize: 14, weight: .semibold)
        }
        counter.font = .systemFont(ofSize: 12)
        counter.textColor = .secondaryLabelColor
        configureEditor()
        voiceMenu.controlSize = .large
        voiceMenu.target = self
        voiceMenu.action = #selector(voiceChanged)
        voiceMenu.setAccessibilityLabel("Voz da leitura")
        modelMenu.controlSize = .large
        modelMenu.addItems(withTitles: ElevenLabsSpeech.Model.allCases.map(\.title))
        modelMenu.selectItem(at: 0)
        modelMenu.setAccessibilityLabel("Modelo da ElevenLabs")
        modelMenu.target = self
        modelMenu.action = #selector(modelChanged)
        voiceID.controlSize = .large
        voiceID.placeholderString = "Cole somente o ID da voz. A chave fica na aba Configuração."
        voiceID.setAccessibilityLabel("ID da voz da ElevenLabs")
        voiceID.cell?.allowsUndo = false
        voiceID.delegate = self
        speed.controlSize = .large
        speed.target = self
        speed.action = #selector(speedChanged)
        speed.isContinuous = true
        speed.setAccessibilityLabel("Velocidade da leitura")
        speedValue.isBordered = false
        speedValue.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        speedValue.contentTintColor = .controlAccentColor
        speedValue.toolTip = "Restaurar velocidade normal"
        speedValue.setAccessibilityLabel("Restaurar velocidade normal")
        speedValue.target = self
        speedValue.action = #selector(resetSpeed)

        status.font = .systemFont(ofSize: 12)
        status.setAccessibilityLabel("Estado da leitura")
        statusIcon.imageScaling = .scaleProportionallyUpOrDown
        configure(readButton, "Ler", "play.fill", #selector(start), large: true)
        readButton.bezelColor = .controlAccentColor
        configure(pauseButton, "Pausar", "pause.fill", #selector(togglePause), large: true)
        configure(stopButton, "Parar", "stop.fill", #selector(stop), large: true)
        stopButton.toolTip = "Interromper a leitura (⌘.)"
        location.font = .systemFont(ofSize: 12)
        location.textColor = .secondaryLabelColor
        location.lineBreakMode = .byTruncatingMiddle
        location.isSelectable = true
        configure(revealButton, "Mostrar no Finder", "folder", #selector(revealRecording))
        reader.onChange = { [weak self] in self?.refresh() }
        reader.onHighlight = { [weak self] in self?.mark($0) }
        switchMode()
        updateText()
    }

    required init?(coder: NSCoder) { nil }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func configure(_ button: NSButton, _ title: String, _ icon: String, _ action: Selector,
                           large: Bool = false) {
        button.controlSize = large ? .large : .regular
        button.bezelStyle = .rounded
        button.title = title
        button.image = symbol(icon)
        button.imagePosition = .imageLeading
        button.target = self
        button.action = action
    }

    private func configureEditor() {
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        editor.isRichText = false
        editor.importsGraphics = false
        editor.drawsBackground = false
        editor.font = .systemFont(ofSize: 17)
        editor.textColor = .labelColor
        editor.textContainerInset = NSSize(width: 14, height: 12)
        editor.allowsUndo = true
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.inlinePredictionType = .no
        if #available(macOS 15.0, *) {
            editor.writingToolsBehavior = .none
            editor.mathExpressionCompletionType = .no
        }
        editor.setAccessibilityLabel("Texto para leitura")
        editor.delegate = self
        hint.font = editor.font
        hint.textColor = .placeholderTextColor
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let margin: CGFloat = 26
        let width = w - margin * 2
        let right = w - margin
        logo.frame = NSRect(x: margin - 2, y: 38, width: 46, height: 46)
        heading.frame = NSRect(x: margin + 52, y: 35, width: width - 435, height: 29)
        subtitle.frame = NSRect(x: margin + 53, y: 66, width: width - 435, height: 19)
        source.frame = NSRect(x: right - 365, y: 43, width: 366, height: 36)
        tabs.frame = NSRect(x: margin - 2, y: 94, width: 235, height: 34)
        let page = NSRect(x: 0, y: 141, width: w, height: bounds.height - 141)
        settingsPage.frame = page
        readingPage.frame = page
        let h = page.height - 36

        settingsCard.frame = NSRect(x: margin, y: 0, width: width, height: online ? 142 : 96)
        settingsTitle.frame = NSRect(x: 18, y: 15, width: width - 36, height: 23)
        settingsNote.frame = NSRect(x: 18, y: 44, width: width - 36, height: 40)
        keyField.frame = NSRect(x: 18, y: 91, width: width - 180, height: 33)
        forgetButton.frame = NSRect(x: width - 154, y: 92, width: 137, height: 31)

        let warningHeight: CGFloat = mode == .openAI ? 90 : 62
        notice.frame = NSRect(x: margin, y: 0, width: width, height: warningHeight)
        warningIcon.frame = NSRect(x: 14, y: 11, width: 21, height: 21)
        warning.frame = NSRect(x: 43, y: 11, width: width - 57, height: warningHeight - 18)

        let top: CGFloat = online ? warningHeight + 14 : 0
        let controlsBottom = h - (customVoice ? 44 : 0)
        let paperHeight = controlsBottom - top - 182
        paper.frame = NSRect(x: margin, y: top, width: width, height: paperHeight)
        editorLabel.frame = NSRect(x: 18, y: 15, width: 48, height: 21)
        counter.frame = NSRect(x: 68, y: 17, width: width - 298, height: 18)
        pasteButton.frame = NSRect(x: width - 213, y: 9, width: 98, height: 30)
        clearButton.frame = NSRect(x: width - 114, y: 9, width: 104, height: 30)
        divider.frame = NSRect(x: 1, y: 48, width: width - 2, height: 1)
        hint.frame = NSRect(x: 18, y: 61, width: width - 36, height: 26)
        scroll.frame = NSRect(x: 1, y: 50, width: width - 3, height: paperHeight - 60)

        let voiceWidth = floor(width * (mode == .elevenLabs ? 0.31 : 0.55))
        let modelX = margin + voiceWidth + 20
        let modelWidth = floor(width * 0.36)
        let sliderX = mode == .elevenLabs ? modelX + modelWidth + 20 : margin + voiceWidth + 28
        let labelY = controlsBottom - 164, menuY = controlsBottom - 140
        voiceLabel.frame = NSRect(x: margin, y: labelY, width: voiceWidth, height: 20)
        voiceMenu.frame = NSRect(x: margin - 3, y: menuY, width: voiceWidth + 6, height: 38)
        modelLabel.frame = NSRect(x: modelX, y: labelY, width: modelWidth, height: 20)
        modelMenu.frame = NSRect(x: modelX - 3, y: menuY, width: modelWidth + 6, height: 38)
        speedLabel.frame = NSRect(x: sliderX, y: labelY, width: 103, height: 20)
        speed.frame = NSRect(x: sliderX, y: menuY, width: right - sliderX, height: 38)
        speedValue.frame = NSRect(x: right - 61, y: labelY - 4, width: 64, height: 26)
        voiceIDLabel.frame = NSRect(x: margin, y: h - 129, width: 85, height: 20)
        voiceID.frame = NSRect(x: margin + 87, y: h - 137, width: width - 87, height: 34)
        bottomLine.frame = NSRect(x: 0, y: h - 83, width: w, height: 1)

        let playWidth: CGFloat = mode == .elevenLabs ? 206 : (online ? 184 : 112)
        let playX = right - playWidth + 3
        readButton.frame = NSRect(x: playX, y: h - 62, width: playWidth, height: 40)
        pauseButton.frame = NSRect(x: playX - 126, y: h - 62, width: 120, height: 40)
        stopButton.frame = NSRect(x: playX - 233, y: h - 62, width: 101, height: 40)
        statusIcon.frame = NSRect(x: margin, y: h - 52, width: 20, height: 20)
        let statusWidth = playX - 233 - margin - 38
        let height = min(70, ceil(status.cell?.cellSize(forBounds:
            NSRect(x: 0, y: 0, width: statusWidth, height: 200)).height ?? 18))
        status.frame = NSRect(x: margin + 27, y: h - 42 - floor(height / 2), width: statusWidth, height: height)
        location.frame = NSRect(x: margin, y: h + 1, width: width - (revealButton.isHidden ? 0 : 180), height: 20)
        revealButton.frame = NSRect(x: right - 172, y: h - 6, width: 175, height: 30)
    }

    @objc private func switchTab() {
        let reading = tabs.selectedSegment == 0
        if reading && keyField.currentEditor() != nil { window?.makeFirstResponder(tabs) }
        readingPage.isHidden = !reading
        settingsPage.isHidden = reading
        if reading { window?.makeFirstResponder(editor) }
        else if online && reader.state == .idle { window?.makeFirstResponder(keyField) }
        else { window?.makeFirstResponder(tabs) }
        refresh()
    }

    func showSettings() {
        tabs.selectedSegment = 1
        switchTab()
    }

    @objc private func switchMode() {
        guard reader.state == .idle, let next = Mode(rawValue: source.selectedSegment) else { return }
        if mode != next {
            // O campo protegido nunca transfere a chave de um provedor para outro.
            clearKeyField()
            mode = next
        }
        notice.isHidden = !online
        modelLabel.isHidden = mode != .elevenLabs
        modelMenu.isHidden = mode != .elevenLabs
        voiceMenu.removeAllItems()
        switch mode {
        case .local:
            subtitle.stringValue = "Síntese local · WAV em Documentos"
            settingsTitle.stringValue = "Vozes locais"
            settingsNote.stringValue = "A leitura neste Mac usa as vozes instaladas. Selecione a OpenAI ou a ElevenLabs para configurar a chave da sessão."
            readButton.title = "Ler"
            readButton.toolTip = "Ler neste Mac (⌘↩)"
            if voices.isEmpty {
                voiceMenu.addItem(withTitle: "Sem voz local em português")
            } else {
                voiceMenu.addItems(withTitles: voices.map(\.title))
                voiceMenu.selectItem(at: localIndex)
            }
        case .openAI:
            subtitle.stringValue = "OpenAI Realtime Mini · Voz por IA"
            configureOnline(provider: "OpenAI", cost: "poderá gerar custos")
            warning.stringValue = OpenAISpeech.costNotice
                + " A IA pode alterar palavras. O app bloqueia trechos com transcrição divergente."
            voiceMenu.addItems(withTitles: OpenAISpeech.voices.map { $0.capitalized })
            voiceMenu.selectItem(at: openAIIndex)
        case .elevenLabs:
            subtitle.stringValue = "Voz por IA em português"
            configureOnline(provider: "ElevenLabs", cost: "consumirá créditos da sua conta")
            voiceMenu.addItems(withTitles: ElevenLabsSpeech.voices.map(\.title))
            voiceMenu.addItem(withTitle: "Outra voz por ID…")
            voiceMenu.selectItem(at: elevenIndex)
        }
        let range = mode == .elevenLabs ? ElevenLabsSpeech.speedRange : 0.5...2.0
        speed.minValue = range.lowerBound
        speed.maxValue = range.upperBound
        speed.doubleValue = mode == .elevenLabs ? elevenSpeed : standardSpeed
        speedChanged()
        modelChanged()
    }

    private func configureOnline(provider: String, cost: String) {
        let action = "Ler com \(provider)"
        readButton.title = action
        readButton.toolTip = "Enviar o texto à \(provider) para gerar a voz"
        warning.stringValue = "Ao clicar em “\(action)”, o texto será enviado à \(provider) e \(cost). A chave fica só na memória desta sessão."
        settingsTitle.stringValue = "Chave da API da \(provider)"
        settingsNote.stringValue = "A chave fica na memória até você apagá-la, trocar de provedor ou encerrar o Sky Voice. Volte à aba Leitura para iniciar."
        keyField.placeholderString = "Chave da API da \(provider)"
        keyField.setAccessibilityLabel("Chave da API da \(provider), apenas na memória desta sessão")
    }

    @objc private func modelChanged() {
        modelMenu.toolTip = modelMenu.indexOfSelectedItem == 0
            ? "O Multilingual v2 reconhece o idioma pelo texto."
            : "O Flash v2.5 usa o idioma português."
        reader.clearMessage()
        refresh()
    }

    @objc private func voiceChanged() {
        let index = voiceMenu.indexOfSelectedItem
        guard index >= 0 else { return }
        if customVoice && index != elevenIndex { discardUnsafeID() }
        switch mode {
        case .local: localIndex = index
        case .openAI: openAIIndex = index
        case .elevenLabs: elevenIndex = index
        }
        reader.clearMessage()
        refresh()
        if customVoice { window?.makeFirstResponder(voiceID) }
    }

    @objc private func speedChanged() {
        speed.doubleValue = (speed.doubleValue * 20).rounded() / 20
        if mode == .elevenLabs { elevenSpeed = speed.doubleValue }
        else { standardSpeed = speed.doubleValue }
        let value = String(format: "%.2f×", speed.doubleValue).replacingOccurrences(of: ".", with: ",")
        speedValue.title = value
        speed.setAccessibilityValueDescription(value)
    }

    @objc private func resetSpeed() {
        speed.doubleValue = 1
        speedChanged()
    }

    private func discardUnsafeID() {
        guard customVoice, voiceIDProblem == .unsafeVoiceID else { return }
        if voiceID.currentEditor() != nil { voiceID.abortEditing() }
        voiceID.stringValue = ""
    }

    private func clearKeyField() {
        discardUnsafeID()
        if keyField.currentEditor() != nil { keyField.abortEditing() }
        keyField.stringValue = ""
    }

    @objc private func forgetKey() {
        guard online, reader.state == .idle else { return }
        clearKeyField()
        reader.clearMessage()
        refresh()
    }

    @objc private func pasteText() {
        guard editor.isEditable else { return }
        window?.makeFirstResponder(editor)
        editor.pasteAsPlainText(nil)
    }

    @objc private func clearText() {
        guard editor.isEditable else { return }
        window?.makeFirstResponder(editor)
        editor.insertText("", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    }

    func textDidChange(_ notification: Notification) {
        // Uma edição externa (por exemplo, desfazer) invalida os índices do realce.
        if reader.state != .idle { reader.stop() }
        updateText()
    }

    func controlTextDidChange(_ obj: Notification) {
        reader.clearMessage()
        refresh()
    }

    private func updateText() {
        let text = editor.string
        let count = text.count
        counter.stringValue = count == 1 ? "1 caractere" : "\(count) caracteres"
        hint.isHidden = !text.isEmpty
        hasText = text.contains { !$0.isWhitespace }
        reader.clearMessage()
        refresh()
    }

    private func refresh() {
        let idle = reader.state == .idle
        let missingVoice = !online && voices.isEmpty
        let idProblem = voiceIDProblem
        let missingKey = online && enteredKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        source.isEnabled = idle
        if editor.isEditable != idle { editor.isEditable = idle }
        voiceMenu.isEnabled = idle && !missingVoice
        modelMenu.isEnabled = idle
        voiceID.isHidden = !customVoice
        voiceIDLabel.isHidden = !customVoice
        voiceID.isEnabled = idle
        keyField.isHidden = !online
        keyField.isEnabled = idle && online
        forgetButton.isHidden = !online
        forgetButton.isEnabled = idle && online && (!enteredKey.isEmpty || idProblem == .unsafeVoiceID)
        speed.isEnabled = idle
        speedValue.isEnabled = idle
        clearButton.isEnabled = idle && !editor.string.isEmpty
        pasteButton.isEnabled = idle
        readButton.isEnabled = !readingPage.isHidden && idle && hasText && !missingVoice && idProblem == nil && !missingKey
        stopButton.isEnabled = !idle && reader.state != .saving
        pauseButton.isEnabled = stopButton.isEnabled
        let file = reader.savedFile
        let path = ((file ?? reader.destination).path as NSString).abbreviatingWithTildeInPath
        location.stringValue = file == nil ? "Salvamento automático em " + path : "Salvo em " + path
        location.toolTip = location.stringValue + "\nO WAV contém a fala. Documentos pode entrar em sincronizações e backups."
        revealButton.isHidden = file == nil
        let paused = reader.state == .paused
        pauseButton.title = paused ? "Retomar" : "Pausar"
        pauseButton.image = symbol(paused ? "play.fill" : "pause.fill")
        var message = reader.message
        if message.isEmpty {
            if missingVoice { message = "Nenhuma voz em português disponível neste Mac." }
            else if idProblem == .unsafeVoiceID { message = ElevenLabsSpeech.Failure.unsafeVoiceID.localizedDescription }
            else if idProblem != nil { message = "Informe um ID de voz válido da ElevenLabs." }
            else if !hasText { message = "Cole um texto para começar" }
            else if missingKey { message = "Informe a chave na aba Configuração." }
            else { message = "Pronto para ler" }
        }
        status.stringValue = message
        status.toolTip = message
        let failed = reader.failed || missingVoice || idProblem == .unsafeVoiceID
        status.textColor = failed ? .labelColor : .secondaryLabelColor
        let icon: String
        switch reader.state {
        case .idle: icon = failed ? "exclamationmark.circle" : (online ? "cloud" : "lock")
        case .playing: icon = "waveform"
        case .paused: icon = "pause.circle"
        case .loading: icon = "hourglass"
        case .saving: icon = "square.and.arrow.down"
        }
        statusIcon.image = symbol(icon)
        statusIcon.contentTintColor = failed ? .systemRed : (idle ? .secondaryLabelColor : .controlAccentColor)
        needsLayout = true
    }

    private func mark(_ range: NSRange?) {
        let layout = editor.layoutManager
        if let old = highlight, NSMaxRange(old) <= editor.string.utf16.count {
            layout?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: old)
        }
        highlight = nil
        guard let range, range.location != NSNotFound, NSMaxRange(range) <= editor.string.utf16.count else { return }
        layout?.addTemporaryAttribute(.backgroundColor, value: NSColor.controlAccentColor.withAlphaComponent(0.22),
                                      forCharacterRange: range)
        highlight = range
        editor.scrollRangeToVisible(NSRange(location: range.location, length: min(1, range.length)))
    }

    var canReadLocal: Bool { !online && readButton.isEnabled }
    var canStop: Bool { stopButton.isEnabled }

    @objc func startLocal() {
        if canReadLocal { start() }
    }

    @objc private func start() {
        guard readButton.isEnabled else { return }
        window?.makeFirstResponder(editor)
        // Confira o valor final também se o clique preceder a notificação de edição.
        guard voiceIDProblem == nil else { refresh(); return }
        let key = enteredKey
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        switch mode {
        case .openAI:
            reader.readOpenAI(editor.string, voice: OpenAISpeech.voices[openAIIndex],
                              speed: speed.doubleValue, key: key)
        case .elevenLabs:
            let model = ElevenLabsSpeech.Model.allCases[modelMenu.indexOfSelectedItem]
            reader.readElevenLabs(editor.string, voiceID: elevenVoiceID, model: model,
                                  speed: speed.doubleValue, key: key)
        case .local:
            reader.readLocal(editor.string, voiceID: voices[localIndex].id, speed: speed.doubleValue)
        }
    }

    @objc func togglePause() { reader.togglePause() }
    @objc func stop() { reader.stop() }

    @objc private func revealRecording() {
        guard let file = reader.savedFile else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    func closeSession() {
        reader.stop()
        clearKeyField()
        voiceID.stringValue = ""
    }
}
