import CoreGraphics
import Foundation

/// Watches one modifier key system-wide and reports press and release.
/// Needs the Accessibility permission.
final class HotkeyMonitor {
    struct Key {
        let keyCode: Int64
        let mask: UInt64
        let label: String

        static func named(_ name: String) -> Key {
            switch name {
            case "rightCommand": return Key(keyCode: 54, mask: 0x10, label: "Right ⌘")
            case "rightControl": return Key(keyCode: 62, mask: 0x2000, label: "Right ⌃")
            case "fn": return Key(keyCode: 63, mask: CGEventFlags.maskSecondaryFn.rawValue, label: "fn")
            default: return Key(keyCode: 61, mask: 0x40, label: "Right ⌥")
            }
        }
    }

    var key: Key
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// Any ordinary key going down (key code), so a recording can be cancelled.
    var onOtherKey: ((Int64) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var isDown = false

    init(key: Key) { self.key = key }

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            if let refcon {
                Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask), callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            guard event.getIntegerValueField(.keyboardEventKeycode) == key.keyCode else { return }
            let down = event.flags.rawValue & key.mask != 0
            guard down != isDown else { return }
            isDown = down
            if down { onPress?() } else { onRelease?() }
        case .keyDown:
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                onOtherKey?(event.getIntegerValueField(.keyboardEventKeycode))
            }
        default:
            break
        }
    }
}
