import AppKit
import AVFoundation
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var config = Config.load()
    private let recorder = Recorder()
    private let hud = HUD()
    private lazy var transcriber = Transcriber(config: config)
    private lazy var hotkey = HotkeyMonitor(key: .named(config.hotkey))
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private var isRecording = false
    private var handsFree = false
    private var isBusy = false
    private var pressedAt = Date.distantPast
    private var history: [String] = []
    private var permissionTimer: Timer?

    private let languages = [("Auto-detect", "auto"), ("English", "en"), ("中文", "zh"), ("Svenska", "sv")]

    func applicationDidFinishLaunching(_ notification: Notification) {
        setIcon(recording: false)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        recorder.onLevel = { [weak self] level in
            guard let self, self.isRecording else { return }
            self.hud.push(level: level)
        }
        hotkey.onPress = { [weak self] in self?.keyPressed() }
        hotkey.onRelease = { [weak self] in self?.keyReleased() }
        hotkey.onOtherKey = { [weak self] code in self?.otherKey(code) }

        AVCaptureDevice.requestAccess(for: .audio) { granted in
            if !granted { log("microphone access denied") }
        }
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(prompt) {
            startHotkey()
        } else {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                if AXIsProcessTrusted() { self?.startHotkey() }
            }
        }

        transcriber.startServer()
        if config.cleanupEnabled {
            let cleaner = Cleaner(config: config)
            Task { await cleaner.warmUp() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        transcriber.stop()
    }

    private func startHotkey() {
        if hotkey.start() {
            permissionTimer?.invalidate()
            permissionTimer = nil
            log("hotkey active: \(hotkey.key.label)")
        }
    }

    private func setIcon(recording: Bool) {
        let name = recording ? "mic.fill" : "mic"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Typess")
        image?.isTemplate = !recording
        statusItem.button?.image = image
        statusItem.button?.contentTintColor = recording ? .systemRed : nil
    }

    // MARK: Dictation

    private func keyPressed() {
        if isRecording {
            if handsFree { finishRecording() }
            return
        }
        guard !isBusy else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            hud.show(.message("Allow microphone access in System Settings"))
            return
        }
        isRecording = true
        handsFree = false
        pressedAt = Date()
        setIcon(recording: true)
        hud.show(.recording(handsFree: false))
        recorder.start { [weak self] message in
            guard let self else { return }
            self.cancelRecording()
            self.hud.show(.message(message))
        }
    }

    private func keyReleased() {
        guard isRecording, !handsFree else { return }
        if Date().timeIntervalSince(pressedAt) < 0.3 {
            // A quick tap keeps listening until the key is tapped again.
            handsFree = true
            hud.show(.recording(handsFree: true))
        } else {
            finishRecording()
        }
    }

    private func otherKey(_ code: Int64) {
        guard isRecording else { return }
        // Escape cancels. Any key typed while the hotkey is held means it is being
        // used as an ordinary modifier, so that is not a dictation either.
        if code == 53 || !handsFree {
            cancelRecording()
        }
    }

    private func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        _ = recorder.stop()
        setIcon(recording: false)
        hud.hide()
    }

    private func finishRecording() {
        isRecording = false
        setIcon(recording: false)
        let samples = recorder.stop()
        let seconds = Double(samples.count) / Recorder.sampleRate
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard seconds >= 0.4, peak > 0.004 else {
            hud.show(.message(seconds < 0.4 ? "Too short" : "No sound heard"))
            return
        }
        isBusy = true
        hud.show(.working("Transcribing…"))
        // Quiet recordings are recognized far less reliably, so bring them up to full level.
        let gain = min(20, 0.9 / peak)
        let audio = gain > 1.2 ? samples.map { $0 * gain } : samples
        let config = self.config
        if config.saveLastRecording {
            try? Recorder.wav(from: audio).write(to: logURL.deletingLastPathComponent().appendingPathComponent("last.wav"))
        }
        Task {
            let started = Date()
            do {
                let raw = try await transcriber.transcribe(wav: Recorder.wav(from: audio))
                guard !raw.isEmpty else {
                    await MainActor.run { self.done(message: "Didn't catch that") }
                    return
                }
                var text = raw
                if config.cleanupEnabled, raw.count >= 12 {
                    await MainActor.run { self.hud.show(.working("Polishing…")) }
                    text = await Cleaner(config: config).clean(raw) ?? raw
                }
                log(String(format: "dictated %.1fs of audio in %.1fs (peak level %.3f)", seconds, Date().timeIntervalSince(started), peak))
                let final = text
                await MainActor.run { self.deliver(final) }
            } catch {
                log("pipeline error: \(error)")
                await MainActor.run { self.done(message: error.localizedDescription) }
            }
        }
    }

    private func deliver(_ text: String) {
        history.insert(text, at: 0)
        if history.count > 10 { history.removeLast() }
        let pasted = Inserter.insert(text + (config.appendSpace ? " " : ""), restoreClipboard: config.restoreClipboard)
        done(message: pasted ? nil : "Copied — press ⌘V to paste")
    }

    private func done(message: String?) {
        isBusy = false
        if let message { hud.show(.message(message)) } else { hud.hide() }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status: String
        if !AXIsProcessTrusted() {
            status = "Needs Accessibility permission"
        } else if !FileManager.default.fileExists(atPath: config.expandedModelPath) {
            status = "Speech model missing"
        } else {
            status = "Hold \(hotkey.key.label) to dictate · tap for hands-free"
        }
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        if !AXIsProcessTrusted() {
            menu.addItem(item("Open Accessibility Settings…", #selector(openAccessibility)))
        }
        menu.addItem(.separator())

        let polishItem = NSMenuItem(title: "Polish", action: nil, keyEquivalent: "")
        let polishMenu = NSMenu()
        let current = config.cleanupEnabled ? (config.polishStyle == "light" ? "light" : "proofread") : "off"
        for (title, mode) in [("Off — paste exactly what was heard", "off"),
                              ("Light — remove fillers, fix punctuation", "light"),
                              ("Proofread — also fix grammar and sentence structure", "proofread")] {
            let entry = item(title, #selector(pickPolish(_:)))
            entry.representedObject = mode
            entry.state = current == mode ? .on : .off
            polishMenu.addItem(entry)
        }
        polishMenu.addItem(.separator())
        polishMenu.addItem(withTitle: "Model: \(config.cleanupModel)", action: nil, keyEquivalent: "")
        polishItem.submenu = polishMenu
        menu.addItem(polishItem)

        let languageItem = NSMenuItem(title: "Language", action: nil, keyEquivalent: "")
        let languageMenu = NSMenu()
        for (title, code) in languages {
            let entry = item(title, #selector(pickLanguage(_:)))
            entry.representedObject = code
            entry.state = config.language == code ? .on : .off
            languageMenu.addItem(entry)
        }
        languageItem.submenu = languageMenu
        menu.addItem(languageItem)

        let recentItem = NSMenuItem(title: "Recent (click to copy)", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu()
        for text in history {
            let short = text.count > 60 ? String(text.prefix(60)) + "…" : text
            let entry = item(short.replacingOccurrences(of: "\n", with: " "), #selector(copyRecent(_:)))
            entry.representedObject = text
            recentMenu.addItem(entry)
        }
        recentItem.submenu = recentMenu
        recentItem.isEnabled = !history.isEmpty
        menu.addItem(recentItem)
        menu.addItem(.separator())

        menu.addItem(item("Edit Settings…", #selector(editSettings)))
        menu.addItem(item("Reload Settings", #selector(reloadSettings)))
        let login = item("Launch at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Typess", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func pickPolish(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? String else { return }
        config.cleanupEnabled = mode != "off"
        if mode != "off" { config.polishStyle = mode }
        config.save()
    }

    @objc private func pickLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        config.language = code
        config.save()
        transcriber.update(config: config)
    }

    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func editSettings() {
        if !FileManager.default.fileExists(atPath: Config.fileURL.path) { config.save() }
        NSWorkspace.shared.open(Config.fileURL)
    }

    @objc private func reloadSettings() {
        config = Config.load()
        hotkey.key = .named(config.hotkey)
        transcriber.update(config: config)
        hud.show(.message("Settings reloaded"))
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            log("launch at login failed: \(error)")
            hud.show(.message("Couldn't change login item"))
        }
    }
}
