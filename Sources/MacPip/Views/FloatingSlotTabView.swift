import AppKit
import SwiftUI

struct FloatingSlotTabView: View {
    let slot: HideSlot
    let appIcon: NSImage?
    let stackCount: Int
    let onReveal: () -> Void

    @State private var isHovering = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "macwindow")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
            }
            .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)

            if stackCount > 1 {
                Text("\(stackCount)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(Color.accentColor, in: Circle())
                    .offset(x: 3, y: 3)
            }
        }
        .scaleEffect(isHovering ? 1.15 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.72), value: isHovering)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            hoverTask?.cancel()
            hoverTask = nil

            guard hovering else { return }
            hoverTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                onReveal()
            }
        }
        .onTapGesture {
            hoverTask?.cancel()
            hoverTask = nil
            onReveal()
        }
        .onDisappear {
            hoverTask?.cancel()
            hoverTask = nil
        }
    }
}
