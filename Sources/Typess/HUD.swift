import AppKit

/// Small pill near the bottom of the screen that shows what the app is doing.
final class HUD {
    enum State {
        case recording(handsFree: Bool)
        case working(String)
        case message(String)
    }

    private let panel: NSPanel
    private let view = HUDView(frame: NSRect(x: 0, y: 0, width: 250, height: 40))
    private var hideTimer: Timer?

    init() {
        panel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = view
    }

    func show(_ state: State) {
        hideTimer?.invalidate()
        view.state = state
        if case .recording = state { view.levels = Array(repeating: 0, count: HUDView.barCount) }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - view.frame.width / 2, y: area.minY + 70))
        }
        panel.orderFrontRegardless()
        if case .message = state {
            hideTimer = Timer.scheduledTimer(withTimeInterval: 2.2, repeats: false) { [weak self] _ in self?.hide() }
        }
    }

    func hide() {
        hideTimer?.invalidate()
        panel.orderOut(nil)
    }

    func push(level: Float) {
        view.levels.removeFirst()
        view.levels.append(CGFloat(level))
        view.needsDisplay = true
    }
}

final class HUDView: NSView {
    static let barCount = 14
    var state: HUD.State = .message("") { didSet { needsDisplay = true } }
    var levels = Array(repeating: CGFloat(0), count: HUDView.barCount)

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.08, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()

        var label: String
        var textX: CGFloat = 20
        switch state {
        case .recording(let handsFree):
            label = handsFree ? "Listening · tap key to finish" : "Listening"
            NSColor.systemRed.setFill()
            let barWidth: CGFloat = 3, gap: CGFloat = 2
            for (i, level) in levels.enumerated() {
                let h = max(3, min(22, 3 + level * 22))
                let x = 18 + CGFloat(i) * (barWidth + gap)
                NSBezierPath(roundedRect: NSRect(x: x, y: bounds.midY - h / 2, width: barWidth, height: h),
                             xRadius: 1.5, yRadius: 1.5).fill()
            }
            textX = 18 + CGFloat(levels.count) * (barWidth + gap) + 8
        case .working(let text), .message(let text):
            label = text
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let string = NSAttributedString(string: label, attributes: attributes)
        let size = string.size()
        let width = bounds.width - textX - 16
        string.draw(with: NSRect(x: textX, y: bounds.midY - size.height / 2, width: width, height: size.height),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
