import AppKit
import ApplicationServices

struct WindowItem: Identifiable, @unchecked Sendable {
    let id: String
    let pid: pid_t
    let appName: String
    let appIcon: NSImage?
    let title: String
    let axWindow: AXUIElement
    let frame: CGRect

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : trimmed
    }
}

struct StackedWindow: Identifiable, @unchecked Sendable {
    let item: WindowItem
    let originalFrame: CGRect
    let screenFrameAppKit: NSRect
    let visibleFrameAppKit: NSRect

    var id: String {
        item.id
    }
}

struct SlotStack: Sendable {
    var windows: [StackedWindow] = []
    var activeIndex: Int = 0

    var activeWindow: StackedWindow? {
        guard !windows.isEmpty else { return nil }
        let safeIndex = min(max(activeIndex, 0), windows.count - 1)
        return windows[safeIndex]
    }
}
