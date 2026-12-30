import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @Bindable var controller: WindowHideController

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if !controller.isAccessibilityGranted {
                permissionBanner
            }

            shortcutGuideSection

            if let statusMessage = controller.statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }

            slotGridSection

            Divider()

            footerSection
        }
        .padding(14)
        .frame(width: 380)
        .onAppear {
            controller.refreshTrustState()
        }
    }

    private var headerSection: some View {
        HStack {
            Label("MacPip", systemImage: "rectangle.split.2x1.fill")
                .font(.headline)
            Spacer()
            Text("숨김 \(controller.totalHiddenCount)개")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary.opacity(0.6), in: Capsule())
        }
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("손쉬운 사용 권한이 필요합니다", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("단축키(⌘+Shift / ⌘+방향키), 창 이동, 가장자리 감지 및 바깥 클릭 감지를 위해 권한이 필요합니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("권한 설정 열기") {
                    controller.openAccessibilitySettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("권한 다시 확인") {
                    controller.refreshTrustState()
                }
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private var shortcutGuideSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            shortcutRow(keys: "⌘ + Shift", description: "창을 작게 줄여 6구역에 놓기")
            shortcutRow(keys: "좌/우 끝 0.15초", description: "해당 슬롯 창 꺼내기")
            shortcutRow(keys: "⌘ + 방향키", description: "꺼낸 창을 잡은 채 스택 전환")
            shortcutRow(keys: "창 클릭 / 이탈", description: "클릭 시 유지 · 바깥 클릭/이탈 시 숨김")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private func shortcutRow(keys: String, description: String) -> some View {
        HStack(spacing: 8) {
            Text(keys)
                .font(.caption2.monospaced().weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.background, in: RoundedRectangle(cornerRadius: 4))
                .frame(width: 106, alignment: .center)
            Text(description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var slotGridSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("슬롯 현황 (좌 3 · 우 3)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(HideSlot.allSlots) { slot in
                    slotCard(slot)
                }
            }
        }
    }

    private func slotCard(_ slot: HideSlot) -> some View {
        let stack = controller.stack(for: slot)
        let isShown = controller.shownSlot == slot
        let count = stack.windows.count

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(slot.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isShown ? Color.green : .primary)

                Spacer()

                if count > 0 {
                    Text("\(count)개")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(
                            isShown ? Color.green.opacity(0.2) : Color.accentColor.opacity(0.2),
                            in: Capsule()
                        )
                        .foregroundStyle(isShown ? .green : .accentColor)
                }
            }

            if let active = stack.activeWindow {
                HStack(spacing: 6) {
                    appIconView(active.item.appIcon)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(active.item.appName)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        if count > 1 {
                            Text("스택 \(stack.activeIndex + 1)/\(count)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(active.item.displayTitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 6) {
                    Button(isShown ? "숨기기" : "꺼내기") {
                        controller.toggleSlot(slot)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)

                    Button("복원") {
                        controller.restoreSlot(slot)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            } else {
                Text("비어 있음")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        .background(
            isShown
                ? Color.green.opacity(0.08)
                : (count > 0 ? Color.accentColor.opacity(0.06) : Color.secondary.opacity(0.06)),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isShown
                        ? Color.green.opacity(0.45)
                        : (count > 0 ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12)),
                    lineWidth: 1
                )
        )
    }

    private var footerSection: some View {
        HStack {
            if controller.totalHiddenCount > 0 {
                Button("모두 복원") {
                    controller.restoreAllWindows()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Spacer()
            Button("MacPip 종료") {
                controller.restoreAllWindows()
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private func appIconView(_ image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
        }
    }
}
