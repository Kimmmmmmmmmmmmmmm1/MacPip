import AppKit
import SwiftUI

@MainActor
final class FloatingSlotOverlayManager {
    private var panels: [HideSlot: NSPanel] = [:]

    var onRevealSlot: ((HideSlot) -> Void)?

    func sync(slots: [HideSlot: SlotStack], shownSlot: HideSlot?) {
        for slot in HideSlot.allSlots {
            guard shownSlot != slot,
                  let stack = slots[slot],
                  let active = stack.activeWindow else {
                panels[slot]?.orderOut(nil)
                continue
            }

            let panel = panels[slot] ?? makePanel(for: slot)
            panels[slot] = panel

            let stackCount = stack.windows.count
            let tabView = FloatingSlotTabView(
                slot: slot,
                appIcon: active.item.appIcon,
                stackCount: stackCount
            ) { [weak self] in
                self?.onRevealSlot?(slot)
            }
            panel.contentView = NSHostingView(rootView: tabView)

            let screenFrame = active.screenFrameAppKit
            let visibleFrame = active.visibleFrameAppKit
            let width: CGFloat = 34
            let height: CGFloat = 34

            let x: CGFloat = (slot.side == .left)
                ? (screenFrame.minX + 2)
                : (screenFrame.maxX - width - 2)

            let bandRatio: CGFloat
            switch slot.band {
            case .top: bandRatio = 5.0 / 6.0
            case .middle: bandRatio = 3.0 / 6.0
            case .bottom: bandRatio = 1.0 / 6.0
            }

            let centerY = screenFrame.minY + screenFrame.height * bandRatio
            let rawY = centerY - (height / 2.0)
            let maxY = max(visibleFrame.minY, visibleFrame.maxY - height)
            let y = min(max(rawY, visibleFrame.minY), maxY)

            let frame = NSRect(x: x, y: y, width: width, height: height)
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
        }
    }

    func hideAll() {
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels.removeAll()
    }

    private func makePanel(for slot: HideSlot) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 34, height: 34),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        return panel
    }
}
