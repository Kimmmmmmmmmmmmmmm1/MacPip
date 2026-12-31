import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
final class HotkeyManager {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isDropChordArmed = false

    var dropShortcut: ShortcutBinding = .defaultDropShortcut {
        didSet {
            isDropChordArmed = false
        }
    }

    var stackModifier: StackModifierPreset = .command
    var isRecordingShortcut = false

    /// Fast in-memory check (no AX IPC) for whether the current frontmost app is excluded.
    var shouldIgnoreFrontmostApp: (() -> Bool)?

    /// Called asynchronously on the main queue after the configured drop shortcut triggers.
    var onHideFocusedWindow: (() -> Void)?

    /// Fast in-memory check (no AX IPC) for whether stack cycling shortcut should be swallowed.
    var shouldSwallowCycleStack: (() -> Bool)?

    /// Called asynchronously on the main queue when cycling the active stack.
    var onCycleStack: ((StackDirection) -> Void)?

    /// Fast in-memory check (no AX IPC) for whether Escape should be swallowed.
    var shouldSwallowCancelDropMode: (() -> Bool)?

    /// Called asynchronously on the main queue when Escape cancels drop mode.
    var onCancelDropMode: (() -> Void)?

    var isRunning: Bool {
        eventTap != nil
    }

    @discardableResult
    func start() -> Bool {
        stop()

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else {
                return Unmanaged.passUnretained(event)
            }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated {
                    manager.reenableTap()
                }
                return Unmanaged.passUnretained(event)
            }

            if type == .flagsChanged {
                let flagsRaw = event.flags.rawValue
                MainActor.assumeIsolated {
                    manager.handleFlagsChanged(flagsRaw: flagsRaw)
                }
                return Unmanaged.passUnretained(event)
            }

            guard type == .keyDown else {
                return Unmanaged.passUnretained(event)
            }

            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flagsRaw = event.flags.rawValue

            let shouldSwallow = MainActor.assumeIsolated {
                manager.handleKeyDown(keyCode: keyCode, flagsRaw: flagsRaw)
            }

            return shouldSwallow ? nil : Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        return true
    }

    func stop() {
        isDropChordArmed = false
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
    }

    private func reenableTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    private func handleFlagsChanged(flagsRaw: UInt64) {
        guard !isRecordingShortcut, dropShortcut.isModifierOnly else {
            isDropChordArmed = false
            return
        }

        let targetFlags = dropShortcut.cgModifiers
        guard !targetFlags.isEmpty else {
            isDropChordArmed = false
            return
        }

        let flags = CGEventFlags(rawValue: flagsRaw).intersection(ShortcutBinding.relevantModifierFlags)

        if flags == targetFlags {
            isDropChordArmed = true
        } else if isDropChordArmed {
            isDropChordArmed = false
            let releasedCleanly = flags.isStrictSubset(of: targetFlags)
            if releasedCleanly && shouldIgnoreFrontmostApp?() != true {
                DispatchQueue.main.async { [weak self] in
                    self?.onHideFocusedWindow?()
                }
            }
        }
    }

    private func handleKeyDown(keyCode: Int64, flagsRaw: UInt64) -> Bool {
        isDropChordArmed = false

        guard !isRecordingShortcut else {
            return false
        }

        let flags = CGEventFlags(rawValue: flagsRaw).intersection(ShortcutBinding.relevantModifierFlags)

        if keyCode == 53 && flags.isEmpty { // Escape
            guard shouldSwallowCancelDropMode?() == true else {
                return false
            }
            DispatchQueue.main.async { [weak self] in
                self?.onCancelDropMode?()
            }
            return true
        }

        if !dropShortcut.isModifierOnly,
           let targetKeyCode = dropShortcut.keyCode,
           keyCode == targetKeyCode,
           flags == dropShortcut.cgModifiers {
            guard shouldIgnoreFrontmostApp?() != true else {
                return false
            }
            DispatchQueue.main.async { [weak self] in
                self?.onHideFocusedWindow?()
            }
            return true
        }

        guard flags == stackModifier.cgFlags else {
            return false
        }

        let direction: StackDirection
        switch keyCode {
        case 123, 126: // Left / Up Arrow
            direction = .previous
        case 124, 125: // Right / Down Arrow
            direction = .next
        default:
            return false
        }

        guard shouldSwallowCycleStack?() == true else {
            return false
        }

        DispatchQueue.main.async { [weak self] in
            self?.onCycleStack?(direction)
        }
        return true
    }
}
