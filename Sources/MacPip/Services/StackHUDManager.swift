import AppKit
import Observation
import SwiftUI

@Observable
@MainActor
final class StackHUDState {
    var appIcon: NSImage?
    var appName: String = ""
    var windowTitle: String = ""
    var activeIndex: Int = 0
    var totalCount: Int = 0
    var slotLabel: String = ""
    var isVisible: Bool = false
}

private struct StackHUDView: View {
    let state: StackHUDState

    var body: some View {
        HStack(spacing: 12) {
            if let appIcon = state.appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 28, height: 28)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(state.appName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if !state.slotLabel.isEmpty {
                        Text(state.slotLabel)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary.opacity(0.6), in: Capsule())
                    }
                }

                if !state.windowTitle.isEmpty {
                    Text(state.windowTitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text("\(state.activeIndex + 1) / \(state.totalCount)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    ForEach(0..<min(state.totalCount, 8), id: \.self) { index in
                        Circle()
                            .fill(index == state.activeIndex ? Color.accentColor : Color.primary.opacity(0.22))
                            .frame(width: 5, height: 5)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 290)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 14, y: 6)
        .opacity(state.isVisible ? 1 : 0)
        .scaleEffect(state.isVisible ? 1.0 : 0.96)
        .offset(y: state.isVisible ? 0 : 8)
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: state.isVisible)
        .padding(18)
    }
}

@MainActor
final class StackHUDManager {
    private var panel: NSPanel?
    private let state = StackHUDState()
    private var hideTask: Task<Void, Never>?

    func show(
        item: WindowItem,
        slot: HideSlot,
        activeIndex: Int,
        totalCount: Int,
        on screen: NSScreen
    ) {
        hideTask?.cancel()
        hideTask = nil

        state.appIcon = item.appIcon
        state.appName = item.appName
        state.windowTitle = item.displayTitle == item.appName ? "" : item.displayTitle
        state.activeIndex = activeIndex
        state.totalCount = totalCount
        state.slotLabel = slot.displayName

        let hudPanel = panel ?? makePanel()
        panel = hudPanel

        let width: CGFloat = 326
        let height: CGFloat = 88
        let x = screen.visibleFrame.midX - (width / 2.0)
        let y = screen.visibleFrame.minY + 34
        hudPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        hudPanel.orderFrontRegardless()

        state.isVisible = true

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(850))
            guard let self, !Task.isCancelled else { return }
            self.state.isVisible = false
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self.panel?.orderOut(nil)
        }
    }

    func hideImmediately() {
        hideTask?.cancel()
        hideTask = nil
        state.isVisible = false
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 326, height: 88),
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
        panel.contentView = NSHostingView(rootView: StackHUDView(state: state))
        return panel
    }
}
