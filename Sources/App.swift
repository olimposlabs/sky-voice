import AppKit

@main
enum SkyVoiceApp {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Sky Voice"

    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow?
    private var content: ReaderView?
    private var reader: Reader?
    private let appName = SkyVoiceApp.displayName

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenus()
        let screenSize = NSScreen.main?.visibleFrame.size ?? NSSize(width: 960, height: 780)
        let frame = NSRect(x: 0, y: 0, width: min(840, max(700, screenSize.width - 58)),
                           height: min(740, max(636, screenSize.height - 40)))
        let window = NSWindow(contentRect: frame,
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.disableSnapshotRestoration()
        window.tabbingMode = .disallowed
        window.title = appName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentMinSize = NSSize(width: 700, height: 636)
        window.delegate = self
        let reader = Reader(local: LocalSpeech(), service: OpenAISpeech(transport: LiveRealtimeSocket.open),
                            player: AudioPlayer(), elevenLabs: ElevenLabsSpeech(transport: SpeechHTTP.ephemeral),
                            archive: AudioArchive(directory: AudioArchive.defaultDirectory))
        self.reader = reader
        let content = ReaderView(frame: frame, appName: appName, reader: reader, voices: LocalSpeech.availableVoices())
        window.contentView = content
        window.initialFirstResponder = content.editor
        self.content = content
        self.window = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(content.editor)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let reader, reader.state == .saving else { return true }
        if reader.onSaveFinished == nil {
            reader.onSaveFinished = { [weak sender] saved in
                if saved { sender?.performClose(nil) }
            }
        }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let reader, reader.state == .saving else { return .terminateNow }
        reader.onSaveFinished = { saved in sender.reply(toApplicationShouldTerminate: saved) }
        return .terminateLater
    }

    func windowWillClose(_ notification: Notification) { content?.closeSession() }
    func applicationWillTerminate(_ notification: Notification) { content?.closeSession() }

    private func makeMenus() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let child = NSMenu(title: title)
            bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = child
            return child
        }
        let app = menu(appName)
        app.addItem(withTitle: "Sobre o " + appName, action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "Configuração…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Ocultar " + appName, action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Encerrar " + appName, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = menu("Editar")
        edit.addItem(withTitle: "Desfazer", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Refazer", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Recortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Colar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Selecionar Tudo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let reading = menu("Leitura")
        reading.addItem(withTitle: "Ler neste Mac", action: #selector(readLocal), keyEquivalent: "\r").target = self
        reading.addItem(withTitle: "Pausar ou retomar", action: #selector(togglePause), keyEquivalent: "p").target = self
        reading.addItem(withTitle: "Parar", action: #selector(stop), keyEquivalent: ".").target = self

        let windows = menu("Janela")
        windows.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Fechar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }

    @objc private func showSettings() { content?.showSettings() }
    @objc private func readLocal() { content?.startLocal() }
    @objc private func togglePause() { content?.togglePause() }
    @objc private func stop() { content?.stop() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(showSettings) { return content != nil }
        if menuItem.action == #selector(readLocal) { return content?.canReadLocal == true }
        return content?.canStop == true
    }
}
