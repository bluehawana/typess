import UIKit

/// The Typess keyboard: one large mic key, plus the few keys needed to stay on
/// it between dictations. A keyboard is not allowed to use the microphone, so
/// the app records and this keyboard types what the app hands back.
final class KeyboardViewController: UIInputViewController {
    private let status = UILabel()
    private let mic = UIButton(type: .system)
    private let globe = UIButton(type: .system)
    private var observer: SignalObserver?
    private var refresh: Timer?

    private var state: String { Shared.defaults.string(forKey: Shared.Key.state) ?? "idle" }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildLayout()
        observer = SignalObserver(.changed) { [weak self] in self?.update() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        globe.isHidden = !needsInputModeSwitchKey
        update()
        // The session can start or end while the keyboard is on screen.
        refresh = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.update() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        refresh?.invalidate()
        if state == "listening" { Shared.post(.cancel) }
    }

    // MARK: Actions

    @objc private func micTapped() {
        guard hasFullAccess else { return }
        guard Shared.sessionAlive else {
            openApp()
            return
        }
        switch state {
        case "idle": Shared.post(.start)
        case "listening": Shared.post(.stop)
        default: break
        }
    }

    @objc private func spaceTapped() { textDocumentProxy.insertText(" ") }
    @objc private func deleteTapped() { textDocumentProxy.deleteBackward() }
    @objc private func returnTapped() { textDocumentProxy.insertText("\n") }

    /// Brings the app to the front so it can start a dictation session.
    private func openApp() {
        guard let url = URL(string: "typess://session") else { return }
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector), let implementation = current.method(for: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                unsafeBitCast(implementation, to: Open.self)(current, selector, url as NSURL, NSDictionary(), nil)
                return
            }
            responder = current.next
        }
        extensionContext?.open(url, completionHandler: nil)
    }

    // MARK: State

    private func update() {
        typeFinishedResult()
        var title = "Tap to speak"
        var color = UIColor.tintColor
        var symbol = "mic.fill"
        var enabled = true
        if !hasFullAccess {
            title = "Turn on Allow Full Access for Typess in Settings › Keyboards"
            enabled = false
        } else if !Shared.sessionAlive {
            title = "Tap to open Typess and start a session"
        } else {
            switch state {
            case "listening":
                title = "Listening… tap to finish"
                color = .systemRed
                symbol = "stop.fill"
            case "transcribing":
                title = "Transcribing…"
                enabled = false
            case "polishing":
                title = "Polishing…"
                enabled = false
            default:
                let notice = Shared.defaults.string(forKey: Shared.Key.notice) ?? ""
                if !notice.isEmpty { title = notice }
            }
        }
        status.text = title
        mic.isEnabled = enabled
        mic.backgroundColor = enabled ? color : .systemGray3
        mic.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .semibold)), for: .normal)
        mic.accessibilityLabel = state == "listening" ? "Stop dictation" : "Start dictation"
    }

    /// Types a finished dictation once, and only while it is still fresh.
    private func typeFinishedResult() {
        let defaults = Shared.defaults
        guard let id = defaults.string(forKey: Shared.Key.resultID),
              id != defaults.string(forKey: Shared.Key.consumedID) else { return }
        defaults.set(id, forKey: Shared.Key.consumedID)
        let age = Date().timeIntervalSince1970 - defaults.double(forKey: Shared.Key.resultAt)
        guard age < 30, let text = defaults.string(forKey: Shared.Key.result), !text.isEmpty else { return }
        textDocumentProxy.insertText(text + " ")
    }

    // MARK: Layout

    private func buildLayout() {
        let height = view.heightAnchor.constraint(equalToConstant: 236)
        height.priority = .defaultHigh
        height.isActive = true

        status.font = .preferredFont(forTextStyle: .footnote)
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.numberOfLines = 2
        status.adjustsFontForContentSizeCategory = true

        mic.tintColor = .white
        mic.layer.cornerRadius = 38
        mic.addTarget(self, action: #selector(micTapped), for: .touchUpInside)
        mic.widthAnchor.constraint(equalToConstant: 76).isActive = true
        mic.heightAnchor.constraint(equalToConstant: 76).isActive = true

        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        style(globe, symbol: "globe", label: "Next keyboard")
        let space = key(title: "space", action: #selector(spaceTapped))
        let delete = key(symbol: "delete.left", label: "Delete", action: #selector(deleteTapped))
        let enter = key(symbol: "return", label: "Return", action: #selector(returnTapped))
        for small in [globe, delete, enter] { small.widthAnchor.constraint(equalToConstant: 52).isActive = true }

        let keys = UIStackView(arrangedSubviews: [globe, space, delete, enter])
        keys.spacing = 6
        keys.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let micRow = UIStackView(arrangedSubviews: [mic])
        micRow.alignment = .center
        micRow.axis = .vertical

        let stack = UIStackView(arrangedSubviews: [status, micRow, keys])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
        ])
    }

    private func key(title: String? = nil, symbol: String? = nil, label: String? = nil, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        if let title { button.setTitle(title, for: .normal) }
        style(button, symbol: symbol, label: label)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func style(_ button: UIButton, symbol: String?, label: String?) {
        if let symbol { button.setImage(UIImage(systemName: symbol), for: .normal) }
        button.accessibilityLabel = label
        button.tintColor = .label
        button.setTitleColor(.label, for: .normal)
        button.backgroundColor = .systemBackground.withAlphaComponent(0.7)
        button.layer.cornerRadius = 8
    }
}
