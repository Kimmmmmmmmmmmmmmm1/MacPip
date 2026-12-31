import AppKit
import Observation
import SwiftUI

@Observable
@MainActor
final class DropZoneOverlayState {
    var hoveredSlot: HideSlot?
    var slotCounts: [HideSlot: Int] = [:]
    var slotIcons: [HideSlot: NSImage?] = [:]
    var windowAppName: String = ""
    var windowAppIcon: NSImage? = nil
    var isVisible: Bool = false
}

struct DropZoneOverlayView: View {
    let state: DropZoneOverlayState
    let allowedSides: Set<SideEdge>
    let showHint: Bool

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if allowedSides.contains(.left) {
                    edgeColumn(side: .left)
                }
                Spacer(minLength: 0)
                if allowedSides.contains(.right) {
                    edgeColumn(side: .right)
                }
            }
            .padding(14)

            if showHint {
                VStack {
                    Spacer()
                    hintPill
                        .padding(.bottom, 28)
                }
            }
        }
        .opacity(state.isVisible ? 1.0 : 0.0)
        .scaleEffect(state.isVisible ? 1.0 : 0.97)
        .animation(.spring(response: 0.18, dampingFraction: 0.85), value: state.isVisible)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    private func edgeColumn(side: SideEdge) -> some View {
        VStack(spacing: 12) {
            ForEach(VerticalBand.allCases, id: \.self) { band in
                let slot = HideSlot(side: side, band: band)
                zoneCard(for: slot)
            }
        }
        .frame(width: 170)
        .frame(maxHeight: .infinity)
    }

    private func zoneCard(for slot: HideSlot) -> some View {
        let isHovered = state.hoveredSlot == slot
        let count = state.slotCounts[slot] ?? 0
        let icon = state.slotIcons[slot] ?? nil

        return VStack(spacing: 8) {
            Text(slot.displayName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isHovered ? Color.accentColor : .primary)

            if count > 0 {
                HStack(spacing: 6) {
                    if let icon {
                        Image(nsImage: icon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 20, height: 20)
                    }
                    Text("스택 \(count)개")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: slot.side == .left ? "arrow.left.to.line" : "arrow.right.to.line")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isHovered ? Color.accentColor : .secondary.opacity(0.75))
            }

            if isHovered {
                Text(count > 0 ? "스택에 추가 (\(count + 1)개)" : "여기에 숨기기")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.accentColor, in: Capsule())
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.24) : Color.clear)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isHovered ? Color.accentColor : Color.primary.opacity(0.24),
                    style: StrokeStyle(
                        lineWidth: isHovered ? 2.5 : 1.25,
                        dash: isHovered ? [] : [6, 5]
                    )
                )
        )
        .shadow(color: Color.black.opacity(isHovered ? 0.18 : 0.10), radius: isHovered ? 14 : 8, y: 4)
        .scaleEffect(isHovered ? 1.02 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isHovered)
    }

    private var hintPill: some View {
        HStack(spacing: 8) {
            if let appIcon = state.windowAppIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 16, height: 16)
            }
            if !state.windowAppName.isEmpty {
                Text(state.windowAppName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("·")
                    .foregroundStyle(.tertiary)
            }
            Text("좌/우 6구역 중 하나에 놓으세요 · ESC 취소")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 10, y: 4)
    }
}
