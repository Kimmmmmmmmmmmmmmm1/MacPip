import AppKit
import SwiftUI

@MainActor
final class FloatingSlotOverlayManager {
    private var panels: [HideSlot: NSPanel] = [:]
    private var hostingViews: [HideSlot: NSHostingView<FloatingSlotTabView>] = [:]

    var onRevealSlot: ((HideSlot) -> Void)?
    var onSelectWindow: ((String, HideSlot) -> Void)?
    var onRestoreSlot: ((HideSlot) -> Void)?
    var onRestoreAll: (() -> Void)?
    var onToggleAppSlotRule: ((StackedWindow, HideSlot) -> Void)?

    func slot(atAppKitPoint point: NSPoint) -> HideSlot? {
        for (slot, panel) in panels where panel.isVisible {
            if panel.frame.insetBy(dx: -4, dy: -4).contains(point) {
                return slot
            }
        }
        return nil
    }

    func sync(
        slots: [HideSlot: SlotStack],
        shownSlot: HideSlot?,
        settings: AppSettings,
        isPro: Bool,
        effectiveStyle: MiniIconStyle,
        effectiveBadgeStyle: StackBadgeStyle
    ) {
        let screens = NSScreen.screens
        let iconSize = settings.miniIconSize.iconDimension
        let panelDimension = settings.miniIconSize.panelDimension
        let idleOpacity = settings.isPaused ? min(settings.miniIconOpacity, 0.45) : settings.miniIconOpacity

        let panelWidth: CGFloat
        let panelHeight: CGFloat
        switch effectiveStyle {
        case .iconOnly, .minimalDot:
            panelWidth = panelDimension
            panelHeight = panelDimension
        case .pillTab:
            panelWidth = iconSize + 14
            panelHeight = iconSize + 18
        }

        for slot in HideSlot.allSlots {
            guard shownSlot != slot,
                  let stack = slots[slot],
                  let active = stack.activeWindow else {
                panels[slot]?.orderOut(nil)
                continue
            }

            let panel = panels[slot] ?? makePanel(width: panelWidth, height: panelHeight)
            panels[slot] = panel

            let isAppRuleSaved = settings.slotRule(for: active.item.bundleID)?.slot == slot
            let tabView = FloatingSlotTabView(
                slot: slot,
                windows: stack.windows,
                activeIndex: min(max(stack.activeIndex, 0), max(stack.windows.count - 1, 0)),
                iconSize: iconSize,
                idleOpacity: idleOpacity,
                hoverDelay: settings.hoverDelay,
                style: effectiveStyle,
                badgeStyle: effectiveBadgeStyle,
                isPro: isPro,
                isAppRuleSavedForSlot: isAppRuleSaved,
                onReveal: { [weak self] in
                    self?.onRevealSlot?(slot)
                },
                onSelectWindow: { [weak self] windowID in
                    self?.onSelectWindow?(windowID, slot)
                },
                onRestoreSlot: { [weak self] in
                    self?.onRestoreSlot?(slot)
                },
                onRestoreAll: { [weak self] in
                    self?.onRestoreAll?()
                },
                onToggleAppSlotRule: { [weak self] in
                    self?.onToggleAppSlotRule?(active, slot)
                }
            )
            if let hostingView = hostingViews[slot] {
                hostingView.rootView = tabView
            } else {
                let hostingView = NSHostingView(rootView: tabView)
                panel.contentView = hostingView
                hostingViews[slot] = hostingView
            }

            // Display-disconnect resilience: fall back to an active outer screen if original was unplugged.
            let targetScreen = screens.first(where: { $0.frame == active.screenFrameAppKit })
                ?? CoordinateConverter.screen(forOuterSide: slot.side, in: screens)
            let screenFrame = targetScreen?.frame ?? active.screenFrameAppKit
            let visibleFrame = targetScreen?.visibleFrame ?? active.visibleFrameAppKit

            let x: CGFloat
            switch effectiveStyle {
            case .iconOnly:
                x = (slot.side == .left)
                    ? (screenFrame.minX + 2)
                    : (screenFrame.maxX - panelWidth - 2)
            case .pillTab, .minimalDot:
                x = (slot.side == .left)
                    ? screenFrame.minX
                    : (screenFrame.maxX - panelWidth)
            }

            let bandRatio: CGFloat
            switch slot.band {
            case .top: bandRatio = 5.0 / 6.0
            case .middle: bandRatio = 3.0 / 6.0
            case .bottom: bandRatio = 1.0 / 6.0
            }

            let centerY = screenFrame.minY + screenFrame.height * bandRatio
            let rawY = centerY - (panelHeight / 2.0)
            let maxY = max(visibleFrame.minY, visibleFrame.maxY - panelHeight)
            let y = min(max(rawY, visibleFrame.minY), maxY)

            let frame = NSRect(x: x, y: y, width: panelWidth, height: panelHeight)
            if panel.frame != frame {
                panel.setFrame(frame, display: true)
            }
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        }
    }

    func hideAll() {
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels.removeAll()
        hostingViews.removeAll()
    }

    private func makePanel(width: CGFloat, height: CGFloat) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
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
