import AppKit
import SwiftUI

@main struct JogwheelApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Jogwheel", systemImage: "dial.medium") {
            Button("Show or Hide Jogwheel") { delegate.toggle() }
            Toggle("Keep on Top", isOn: Bindable(delegate.model).keepOnTop)
            Toggle("Hold", isOn: Bindable(delegate.model).isLocked)
            Divider()
            Link("Check for Updates on GitHub", destination: URL(string: "https://github.com/HaciyevAga/jogwheel/releases")!)
            Button("Quit Jogwheel") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = PlayerModel()
    private let click = WheelClick()
    private var panel: DevicePanel?
    private var connectWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = DevicePanel(model: model)
        self.panel = panel
        model.onKeepOnTop = { [weak panel] in panel?.level = $0 ? .floating : .normal }
        model.playClick = { [click] in Task { await click.play() } }
        model.chooseFolder = { [weak self] in self?.chooseFolder() }
        model.chooseMediaFolder = { [weak self] library in if let folder = self?.pick("a folder with your \(library.kind)", several: false).first { library.pick(folder) } }
        model.showConnect = { [weak self] in self?.showConnect() }
        // In sight, but without the keyboard, or whatever the user is typing would end the alarm.
        model.onAlarm = { [weak panel] in panel?.orderFrontRegardless() }
        model.start()
        panel.show()
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop() }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { panel?.show(); return false }

    func toggle() {
        guard let panel else { return }
        if panel.isVisible { panel.orderOut(nil) } else { panel.show() }
    }

    private func chooseFolder() {
        let folders = pick("folders with your music", several: true)
        if !folders.isEmpty { model.library.add(folders) }
    }

    private func pick(_ what: String, several: Bool) -> [URL] {
        let open = NSOpenPanel()
        open.canChooseDirectories = true
        open.canChooseFiles = false
        open.allowsMultipleSelection = several
        open.message = "Choose \(what). Jogwheel can read \(several ? "them" : "it") but never change \(several ? "them" : "it")."
        open.prompt = several ? "Add" : "Choose"
        open.level = .modalPanel
        NSApp.activate()
        return open.runModal() == .OK ? open.urls : []
    }

    private func showConnect() {
        let window = connectWindow ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Connect Spotify Playlists"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentViewController = NSHostingController(rootView: ConnectView(account: model.account) { [weak window] in window?.close() })
        if connectWindow == nil { window.center() }
        connectWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

/// A borderless window shaped like the device.
final class DevicePanel: NSPanel {
    private let model: PlayerModel

    init(model: PlayerModel) {
        self.model = model
        super.init(contentRect: NSRect(origin: .zero, size: model.player.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Jogwheel"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        level = model.keepOnTop ? .floating : .normal
        collectionBehavior = [.fullScreenAuxiliary]
        contentView = NSHostingView(rootView: DeviceView(model: model))
        let restored = setFrameUsingName("Device")
        setFrameAutosaveName("Device")
        setContentSize(model.player.size)
        // Also covers a display that is no longer connected.
        if !restored || !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) { center() }
        model.onPlayer = { [weak self] in self?.fit() }
    }

    /// Takes the size of the player that was just picked.
    private func fit() {
        setFrame(Self.frame(for: model.player.size, replacing: frame, in: display), display: true)
        invalidateShadow()
    }
    private var display: CGRect { (screen ?? .main)?.visibleFrame ?? frame }

    /// The middle of the top edge stays where it was, and with it the player's screen, unless the new size would reach past the display.
    static func frame(for size: CGSize, replacing old: CGRect, in display: CGRect) -> CGRect {
        CGRect(x: max(display.minX, min(old.midX - size.width / 2, display.maxX - size.width)), y: max(display.minY, min(old.maxY, display.maxY) - size.height), width: size.width, height: size.height)
    }

    override var canBecomeKey: Bool { true }

    /// Comes up above other apps' windows. makeKeyAndOrderFront stays behind them while another app is active.
    func show() {
        orderFrontRegardless()
        makeKey()
    }

    override func keyDown(with event: NSEvent) {
        if model.type(event) { return }
        let command = event.modifierFlags.contains(.command)
        switch event.specialKey {
        case .upArrow: model.turn(-1)
        case .downArrow: model.turn(1)
        case .rightArrow: model.press(command ? .next : .select)
        case .leftArrow: model.press(command ? .previous : .menu)
        case .carriageReturn, .enter: model.press(.select)
        case .delete, .backspace: model.press(.menu)
        default:
            switch event.charactersIgnoringModifiers {
            case " ": model.press(.playPause)
            case "\u{1B}": model.press(.menu)
            default: super.keyDown(with: event)
            }
        }
    }
}

/// Each user brings their own Spotify Client ID, because Spotify allows only five people per ID.
struct ConnectView: View {
    let account: SpotifyLibrary
    let done: () -> Void
    @State private var clientID = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Spotify asks each person to make their own free key. You need Spotify Premium. Jogwheel can only read your playlists and liked songs, never change them.")
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) { Text("1. Open the"); Link("Spotify developer dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!); Text("and create an app.") }
                HStack(spacing: 6) {
                    Text("2. Add this redirect URI:")
                    Text(SpotifyLibrary.redirect).textSelection(.enabled).font(.callout.monospaced())
                    Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(SpotifyLibrary.redirect, forType: .string) }.controlSize(.small)
                }
                Text("3. Select Web API, save, then copy the Client ID here:")
            }
            TextField("Client ID", text: $clientID).textFieldStyle(.roundedBorder)
            if let problem { Text(problem).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Connect") {
                    problem = nil
                    Task {
                        do { try await account.connect(clientID: clientID.trimmingCharacters(in: .whitespacesAndNewlines)); done() }
                        catch { problem = error.localizedDescription }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(clientID.isEmpty || account.state == .connecting)
            }
        }
        .padding(20)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { clientID = account.clientID }
    }
}
