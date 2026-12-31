import AppKit
import SwiftUI

struct FloatingSlotTabView: View {
    let slot: HideSlot
    let windows: [StackedWindow]
    let activeIndex: Int
    let iconSize: CGFloat
    let idleOpacity: Double
    let hoverDelay: TimeInterval
    let style: MiniIconStyle
    let badgeStyle: StackBadgeStyle
    let isPro: Bool
    let isAppRuleSavedForSlot: Bool
    let onReveal: () -> Void
    let onSelectWindow: (String) -> Void
    let onRestoreSlot: () -> Void
    let onRestoreAll: () -> Void
    let onToggleAppSlotRule: () -> Void

    @State private var isHovering = false
    @State private var hoverTask: Task<Void, Never>?

    private var activeWindow: StackedWindow? {
        guard !windows.isEmpty else { return nil }
        let safeIndex = min(max(activeIndex, 0), windows.count - 1)
        return windows[safeIndex]
    }

    private var tooltipText: String {
        guard let active = activeWindow else { return slot.displayName }
        if windows.count > 1 {
            return "\(active.item.appName) 외 \(windows.count - 1)개 (\(slot.displayName))"
        }
        return "\(active.item.displayTitle) (\(slot.displayName))"
    }

    private var iconWithBadge: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let appIcon = activeWindow?.item.appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: iconSize, height: iconSize)
                } else {
                    Image(systemName: "macwindow")
                        .font(.system(size: iconSize * 0.68, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: iconSize, height: iconSize)
                }
            }
            .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)

            if windows.count > 1 {
                badgeView
            }
        }
    }

    @ViewBuilder
    private var badgeView: some View {
        switch badgeStyle {
        case .accent:
            Text("\(windows.count)")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 14, height: 14)
                .background(Color.accentColor, in: Circle())
                .offset(x: 3, y: 3)
        case .monochrome:
            Text("\(windows.count)")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 14, height: 14)
                .background(Color.black.opacity(0.75), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5))
                .offset(x: 3, y: 3)
        case .hidden:
            EmptyView()
        }
    }

    private var pillShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: slot.side == .left ? 0 : 12,
            bottomLeadingRadius: slot.side == .left ? 0 : 12,
            bottomTrailingRadius: slot.side == .left ? 12 : 0,
            topTrailingRadius: slot.side == .left ? 12 : 0,
            style: .continuous
        )
    }

    @ViewBuilder
    private var styledContent: some View {
        switch style {
        case .iconOnly:
            iconWithBadge
                .scaleEffect(isHovering ? 1.15 : 1.0)
                .opacity(isHovering ? 1.0 : idleOpacity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .pillTab:
            ZStack {
                pillShape
                    .fill(.ultraThinMaterial)
                    .overlay(
                        pillShape.strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
                    )
                    .shadow(color: Color.black.opacity(0.18), radius: 3, y: 1)
                iconWithBadge
                    .scaleEffect(isHovering ? 1.10 : 1.0)
            }
            .opacity(isHovering ? 1.0 : idleOpacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .minimalDot:
            ZStack(alignment: slot.side == .left ? .leading : .trailing) {
                if isHovering {
                    iconWithBadge
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    Capsule(style: .continuous)
                        .fill(
                            windows.count > 1
                                ? AnyShapeStyle(Color.accentColor.opacity(0.88))
                                : AnyShapeStyle(Color.primary.opacity(0.72))
                        )
                        .frame(width: 5, height: 28)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5)
                        )
                        .shadow(color: Color.black.opacity(0.28), radius: 2, y: 1)
                        .padding(slot.side == .left ? .leading : .trailing, 2)
                        .opacity(idleOpacity)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: slot.side == .left ? .leading : .trailing)
        }
    }

    var body: some View {
        styledContent
            .animation(.spring(response: 0.2, dampingFraction: 0.72), value: isHovering)
            .contentShape(Rectangle())
            .help(tooltipText)
            .onHover { hovering in
                isHovering = hovering
                hoverTask?.cancel()
                hoverTask = nil

                guard hovering else { return }
                let delayMs = max(Int((hoverDelay * 1000).rounded()), 50)
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(delayMs))
                    guard !Task.isCancelled else { return }
                    onReveal()
                }
            }
            .onTapGesture {
                hoverTask?.cancel()
                hoverTask = nil
                onReveal()
            }
            .contextMenu {
                Section(slot.displayName) {
                    ForEach(Array(windows.enumerated()), id: \.element.id) { index, stacked in
                        Button {
                            hoverTask?.cancel()
                            hoverTask = nil
                            onSelectWindow(stacked.id)
                        } label: {
                            if index == activeIndex {
                                Label(stacked.item.displayTitle, systemImage: "checkmark")
                            } else {
                                Text(stacked.item.displayTitle)
                            }
                        }
                    }
                }

                Divider()

                if isPro && activeWindow?.item.bundleID != nil {
                    Button {
                        onToggleAppSlotRule()
                    } label: {
                        if isAppRuleSavedForSlot {
                            Label("\(slot.displayName) 슬롯 규칙 해제", systemImage: "pin.slash")
                        } else {
                            Label("이 앱을 항상 \(slot.displayName)으로 기억", systemImage: "pin")
                        }
                    }
                }

                Button("이 슬롯 복원") {
                    onRestoreSlot()
                }
                Button("모든 창 복원") {
                    onRestoreAll()
                }
            }
            .onDisappear {
                hoverTask?.cancel()
                hoverTask = nil
            }
    }
}
