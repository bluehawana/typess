import Foundation

/// What the app and its keyboard share: settings, the current dictation state
/// and the finished text, all kept in the app group's defaults, plus the
/// signals they send each other.
enum Shared {
    static let groupID = Bundle.main.object(forInfoDictionaryKey: "TypessAppGroup") as? String ?? ""
    static let defaults = UserDefaults(suiteName: groupID) ?? .standard

    enum Key {
        /// Time the app last confirmed its dictation session is running.
        static let aliveAt = "aliveAt"
        /// idle, listening, transcribing or polishing.
        static let state = "state"
        static let result = "result"
        static let resultID = "resultID"
        static let resultAt = "resultAt"
        /// Last result the keyboard typed, so none is typed twice.
        static let consumedID = "consumedID"
        static let notice = "notice"
        /// off, light or proofread.
        static let polishStyle = "polishStyle"
        /// A locale identifier such as en-US, or "system".
        static let language = "language"
    }

    enum Signal: String {
        case start, stop, cancel
        /// The app changed the state or produced a result.
        case changed

        var name: CFString { "\(Shared.groupID).\(rawValue)" as CFString }
    }

    static func post(_ signal: Signal) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(signal.name), nil, nil, true)
    }

    /// True while the app is running a dictation session the keyboard can use.
    static var sessionAlive: Bool {
        Date().timeIntervalSince1970 - defaults.double(forKey: Key.aliveAt) < 3
    }
}

/// Calls `handler` on the main queue whenever the other process posts `signal`.
final class SignalObserver {
    private let signal: Shared.Signal
    private let handler: () -> Void

    init(_ signal: Shared.Signal, handler: @escaping () -> Void) {
        self.signal = signal
        self.handler = handler
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let me = Unmanaged<SignalObserver>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.async { me.handler() }
            },
            signal.name, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                           Unmanaged.passUnretained(self).toOpaque(),
                                           CFNotificationName(signal.name), nil)
    }
}
