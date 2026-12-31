import AppKit
import ApplicationServices

@MainActor
final class AccessibilityService {
    private static let minimumWindowSize = CGSize(width: 100, height: 80)
    private static let messagingTimeout: Float = 0.15

    private func applyTimeout(_ element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
    }

    func isTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func focusedWindow() -> WindowItem? {
        guard isTrusted(),
              let frontApp = NSWorkspace.shared.frontmostApplication else {
            return nil
        }
        return standardWindow(for: frontApp)
    }

    func standardWindow(for app: NSRunningApplication) -> WindowItem? {
        guard isTrusted(),
              app.activationPolicy == .regular,
              !app.isTerminated,
              !app.isHidden,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        applyTimeout(appElement)

        let candidateWindow: AXUIElement? =
            copyAXElement(appElement, attribute: kAXFocusedWindowAttribute)
            ?? copyAXElement(appElement, attribute: kAXMainWindowAttribute)
            ?? copyAXElements(appElement, attribute: kAXWindowsAttribute)?.first { window in
                applyTimeout(window)
                let subrole = copyString(window, attribute: kAXSubroleAttribute)
                let minimized = copyBool(window, attribute: kAXMinimizedAttribute) ?? false
                return (subrole == nil || subrole == (kAXStandardWindowSubrole as String)) && !minimized
            }

        guard let window = candidateWindow else { return nil }
        applyTimeout(window)

        if let subrole = copyString(window, attribute: kAXSubroleAttribute),
           subrole != (kAXStandardWindowSubrole as String) {
            return nil
        }

        if let isMinimized = copyBool(window, attribute: kAXMinimizedAttribute), isMinimized {
            return nil
        }

        guard let frame = frame(of: window),
              frame.width >= Self.minimumWindowSize.width,
              frame.height >= Self.minimumWindowSize.height else {
            return nil
        }

        let appName = app.localizedName ?? "Unknown App"
        let title = copyString(window, attribute: kAXTitleAttribute) ?? ""
        let id = "\(app.processIdentifier)-\(CFHash(window))"

        return WindowItem(
            id: id,
            pid: app.processIdentifier,
            bundleID: app.bundleIdentifier,
            appName: appName,
            appIcon: app.icon,
            title: title,
            axWindow: window,
            frame: frame
        )
    }

    func isSameWindow(_ lhs: AXUIElement, _ rhs: AXUIElement) -> Bool {
        CFEqual(lhs, rhs)
    }

    func position(of window: AXUIElement) -> CGPoint? {
        applyTimeout(window)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success,
              let axValue = value,
              CFGetTypeID(axValue) == AXValueGetTypeID() else {
            return nil
        }

        var point = CGPoint.zero
        guard AXValueGetValue(axValue as! AXValue, .cgPoint, &point) else {
            return nil
        }
        return point
    }

    func size(of window: AXUIElement) -> CGSize? {
        applyTimeout(window)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &value) == .success,
              let axValue = value,
              CFGetTypeID(axValue) == AXValueGetTypeID() else {
            return nil
        }

        var size = CGSize.zero
        guard AXValueGetValue(axValue as! AXValue, .cgSize, &size) else {
            return nil
        }
        return size
    }

    func frame(of window: AXUIElement) -> CGRect? {
        guard let origin = position(of: window),
              let size = size(of: window) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    @discardableResult
    func setPosition(_ point: CGPoint, of window: AXUIElement) -> Bool {
        applyTimeout(window)
        var mutablePoint = point
        guard let axValue = AXValueCreate(.cgPoint, &mutablePoint) else {
            return false
        }
        return AXUIElementSetAttributeValue(
            window,
            kAXPositionAttribute as CFString,
            axValue
        ) == .success
    }

    @discardableResult
    func setSize(_ size: CGSize, of window: AXUIElement) -> Bool {
        applyTimeout(window)
        var mutableSize = size
        guard let axValue = AXValueCreate(.cgSize, &mutableSize) else {
            return false
        }
        return AXUIElementSetAttributeValue(
            window,
            kAXSizeAttribute as CFString,
            axValue
        ) == .success
    }

    func isValid(window: AXUIElement) -> Bool {
        position(of: window) != nil && size(of: window) != nil
    }

    func isValid(window: AXUIElement, pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
            return false
        }
        if app.isHidden || isMinimized(window: window) {
            return true
        }
        return position(of: window) != nil && size(of: window) != nil
    }

    func windowCount(for pid: pid_t) -> Int {
        let appElement = AXUIElementCreateApplication(pid)
        applyTimeout(appElement)
        guard let windows = copyAXElements(appElement, attribute: kAXWindowsAttribute) else {
            return 0
        }
        return windows.filter { window in
            applyTimeout(window)
            let subrole = copyString(window, attribute: kAXSubroleAttribute)
            return subrole == nil || subrole == (kAXStandardWindowSubrole as String)
        }.count
    }

    @discardableResult
    func setMinimized(_ minimized: Bool, of window: AXUIElement) -> Bool {
        applyTimeout(window)
        return AXUIElementSetAttributeValue(
            window,
            kAXMinimizedAttribute as CFString,
            minimized ? kCFBooleanTrue : kCFBooleanFalse
        ) == .success
    }

    func isMinimized(window: AXUIElement) -> Bool {
        applyTimeout(window)
        return copyBool(window, attribute: kAXMinimizedAttribute) ?? false
    }

    @discardableResult
    func hideApp(pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
            return false
        }
        return app.hide()
    }

    func unhideApp(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid),
              !app.isTerminated,
              app.isHidden else {
            return
        }
        app.unhide()
    }

    func raiseAndActivate(window: AXUIElement, pid: pid_t) {
        applyTimeout(window)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        if let app = NSRunningApplication(processIdentifier: pid) {
            activateApp(app)
        }
    }

    func activateApp(_ app: NSRunningApplication) {
        guard !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        app.activate()
    }

    // MARK: - Helpers

    private func copyAXElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let cfValue = value,
              CFGetTypeID(cfValue) == AXUIElementGetTypeID() else {
            return nil
        }
        return (cfValue as! AXUIElement)
    }

    private func copyAXElements(_ element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? [AXUIElement]
    }

    private func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func copyBool(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let number = value as? NSNumber else {
            return nil
        }
        return number.boolValue
    }
}
