import AppKit
import SwiftUI

@MainActor
final class DropZoneOverlayManager {
    static let zoneHitWidth: CGFloat = 190.0

    private struct ScreenOverlay {
        let screen: NSScreen
        let screenCG: CGRect
        let allowedSides: Set<SideEdge>
        let panel: NSPanel
    }

    private var overlays: [ScreenOverlay] = []
    private var panelPool: [NSPanel] = []
    private let state = DropZoneOverlayState()

    func show(
        slots: [HideSlot: SlotStack],
        draggingAppName: String,
        draggingAppIcon: NSImage? = nil,
        activeScreen: NSScreen?
    ) {
        hide()

        var counts: [HideSlot: Int] = [:]
        var icons: [HideSlot: NSImage?] = [:]
        for slot in HideSlot.allSlots {
            let stack = slots[slot]
            counts[slot] = stack?.windows.count ?? 0
            icons[slot] = stack?.activeWindow?.item.appIcon
        }

        state.slotCounts = counts
        state.slotIcons = icons
        state.windowAppName = draggingAppName
        state.windowAppIcon = draggingAppIcon
        state.hoveredSlot = nil
        state.isVisible = false

        let screens = NSScreen.screens
        let eligible: [(screen: NSScreen, allowedSides: Set<SideEdge>)] = screens.compactMap { screen in
            let allowed = CoordinateConverter.allowedSides(for: screen, in: screens)
            guard !allowed.isEmpty else { return nil }
            return (screen: screen, allowedSides: allowed)
        }

        let activeHasOverlay = eligible.contains { $0.screen.frame == activeScreen?.frame }

        for (index, entry) in eligible.enumerated() {
            let showHint = activeHasOverlay
                ? (entry.screen.frame == activeScreen?.frame)
                : (index == 0)

            let panel = panelPool.popLast() ?? makePanel()
            let rootView = DropZoneOverlayView(
                state: state,
                allowedSides: entry.allowedSides,
                showHint: showHint
            )
            if let hostingView = panel.contentView as? NSHostingView<DropZoneOverlayView> {
                hostingView.rootView = rootView
            } else {
                panel.contentView = NSHostingView(rootView: rootView)
            }
            if panel.frame != entry.screen.frame {
                panel.setFrame(entry.screen.frame, display: true)
            }
            panel.orderFrontRegardless()

            overlays.append(
                ScreenOverlay(
                    screen: entry.screen,
                    screenCG: CoordinateConverter.appKitToCG(entry.screen.frame),
                    allowedSides: entry.allowedSides,
                    panel: panel
                )
            )
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, !self.overlays.isEmpty else { return }
            self.state.isVisible = true
        }
    }

    @discardableResult
    func updateHover(atCGPoint cgPoint: CGPoint) -> (slot: HideSlot, screen: NSScreen)? {
        var matched: (slot: HideSlot, screen: NSScreen)?

        for overlay in overlays {
            let screenCG = overlay.screenCG
            guard cgPoint.y >= screenCG.minY && cgPoint.y <= screenCG.maxY else {
                continue
            }

            if overlay.allowedSides.contains(.left),
               cgPoint.x >= screenCG.minX && cgPoint.x <= screenCG.minX + Self.zoneHitWidth {
                let band = HideSlot.band(forCGY: cgPoint.y, in: screenCG)
                matched = (HideSlot(side: .left, band: band), overlay.screen)
                break
            }

            if overlay.allowedSides.contains(.right),
               cgPoint.x >= screenCG.maxX - Self.zoneHitWidth && cgPoint.x <= screenCG.maxX {
                let band = HideSlot.band(forCGY: cgPoint.y, in: screenCG)
                matched = (HideSlot(side: .right, band: band), overlay.screen)
                break
            }
        }

        if state.hoveredSlot != matched?.slot {
            state.hoveredSlot = matched?.slot
        }
        return matched
    }

    func hide() {
        state.isVisible = false
        state.hoveredSlot = nil
        for overlay in overlays {
            overlay.panel.orderOut(nil)
            panelPool.append(overlay.panel)
        }
        overlays.removeAll()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}
