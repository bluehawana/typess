// End-to-end check of the installed Mac app: presses the dictation key,
// speaks a sentence through the speakers, and reports what Typess pasted.
//
//   scripts/live-test.sh "Sentence to speak" [voice]
//
// The script runs this file twice. As an app (`window` mode) it shows a text
// window and reports what gets pasted into it. From the terminal (`press`
// mode) it holds the dictation key while the sentence is spoken; the terminal
// needs the Accessibility permission for that. The key is only pressed after
// the window has confirmed it has keyboard focus, so the dictation can never
// be pasted into another app.
//
// Typess must be running with the default Right Option hotkey, and the
// microphone must be able to hear the speakers.
import AppKit

func hotkey(down: Bool) {
    guard let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 61, keyDown: down)
    else { return }
    event.type = .flagsChanged
    event.flags = CGEventFlags(rawValue: down ? 0x80040 : 0)
    event.post(tap: .cghidEventTap)
}

let arguments = CommandLine.arguments
if arguments.count > 2, arguments[1] == "press" {
    // TYPESS_TEST_MODE: hold (default), tap (hands-free) or cancel (Esc while holding).
    let mode = ProcessInfo.processInfo.environment["TYPESS_TEST_MODE"] ?? "hold"
    hotkey(down: true)
    if mode == "tap" {
        Thread.sleep(forTimeInterval: 0.1)
        hotkey(down: false)
    }
    Thread.sleep(forTimeInterval: 0.8)
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = (arguments.count > 3 ? ["-v", arguments[3]] : []) + [arguments[2]]
    try? say.run()
    say.waitUntilExit()
    Thread.sleep(forTimeInterval: 0.6)
    switch mode {
    case "tap":
        hotkey(down: true)
        Thread.sleep(forTimeInterval: 0.1)
        hotkey(down: false)
    case "cancel":
        let source = CGEventSource(stateID: .hidSystemState)
        CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: false)?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.2)
        hotkey(down: false)
    default:
        hotkey(down: false)
    }
    exit(0)
}

// Window mode: TYPESS_TEST_DIR receives `ready` once focused and `result` at the end.
let directory = ProcessInfo.processInfo.environment["TYPESS_TEST_DIR"] ?? NSTemporaryDirectory()
let previous = NSWorkspace.shared.frontmostApplication
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let menu = NSMenu()
let editItem = NSMenuItem()
let edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
editItem.submenu = edit
menu.addItem(editItem)
app.mainMenu = menu

let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 640, height: 160),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.title = "Typess live test: please don't type"
let text = NSTextView(frame: window.contentView!.bounds)
text.font = .systemFont(ofSize: 15)
window.contentView!.addSubview(text)
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
window.makeFirstResponder(text)

func write(_ name: String, _ content: String) {
    try? content.write(toFile: directory + "/" + name, atomically: true, encoding: .utf8)
}

DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
    guard app.isActive, window.isKeyWindow else {
        write("result", "aborted: the test window could not take keyboard focus\n")
        exit(2)
    }
    write("ready", "")
}
// The script removes `ready` when the key has been released; report a little later.
Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
    guard FileManager.default.fileExists(atPath: directory + "/released") else { return }
    try? FileManager.default.removeItem(atPath: directory + "/released")
    DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
        let pasted = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let stillFocused = app.isActive && window.isKeyWindow
        write("result", "pasted: \(pasted.isEmpty ? "<nothing>" : pasted)\nwindow kept focus: \(stillFocused)\n")
        previous?.activate()
        exit(pasted.isEmpty ? 1 : 0)
    }
}
app.run()
