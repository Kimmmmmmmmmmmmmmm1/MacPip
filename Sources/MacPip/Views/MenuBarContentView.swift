import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @Bindable var controller: WindowHideController
    let onShowSettings: () -> Void

    @State private var expandedSlots: Set<HideSlot> = []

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

            if controller.settings.isPaused {
                pausedBanner
            }

            slotsTabContent

            Divider()

            footerSection
        }
        .padding(14)
        .frame(width: 396)
        .onAppear {
            controller.refreshTrustState()
        }
    }

    // MARK: - Header & Banners

    private var headerSection: some View {
        HStack(spacing: 8) {
            Label("MacPip", systemImage: "rectangle.split.2x1.fill")
                .font(.headline)

            if controller.isPro {
                Text("PRO")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        LinearGradient(
                            colors: [Color.indigo, Color.accentColor],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
            }

            Spacer()

            Button {
                controller.settings.isPaused.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: controller.settings.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(controller.settings.isPaused ? "재개" : "일시 중지")
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    controller.settings.isPaused
                        ? Color.orange.opacity(0.22)
                        : Color.secondary.opacity(0.14),
                    in: Capsule()
                )
                .foregroundStyle(controller.settings.isPaused ? .orange : .primary)
            }
            .buttonStyle(.plain)

            Text("숨김 \(controller.totalHiddenCount)개")
                .font(.caption2.weight(.semibold))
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

            Text("단축키(⌘+Shift / ⌘+방향키), 창 이동, 가장자리 감지 및 클릭 감지를 위해 권한이 필요합니다.")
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

    private var pausedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.orange)
            Text("일시 중지됨 · 단축키와 자동 감지가 멈춰 있습니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Slots

    private var slotsTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let statusMessage = controller.statusMessage {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .transition(.opacity)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("슬롯 현황 (좌 3 · 우 3)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if controller.isPro && !controller.settings.appSlotRules.isEmpty {
                        Button {
                            controller.autoStashAllRuleApps()
                        } label: {
                            Label("규칙 자동 수납", systemImage: "tray.and.arrow.down.fill")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(HideSlot.allSlots) { slot in
                        slotCard(slot)
                    }
                }
            }

            shortcutGuideSection
        }
    }

    private func slotCard(_ slot: HideSlot) -> some View {
        let stack = controller.stack(for: slot)
        let isShown = controller.shownSlot == slot
        let count = stack.windows.count
        let isExpanded = expandedSlots.contains(slot)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(slot.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isShown ? Color.green : .primary)

                Spacer()

                if count > 1 {
                    Button {
                        if isExpanded {
                            expandedSlots.remove(slot)
                        } else {
                            expandedSlots.insert(slot)
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text("\(count)개")
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 7, weight: .bold))
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            isShown ? Color.green.opacity(0.2) : Color.accentColor.opacity(0.2),
                            in: Capsule()
                        )
                        .foregroundStyle(isShown ? .green : .accentColor)
                    }
                    .buttonStyle(.plain)
                } else if count == 1 {
                    Text("1개")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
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

                if count > 1 && isExpanded {
                    VStack(spacing: 3) {
                        ForEach(Array(stack.windows.enumerated()), id: \.element.id) { index, stacked in
                            HStack(spacing: 4) {
                                Button {
                                    controller.selectAndRevealWindow(id: stacked.id, in: slot)
                                } label: {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(index == stack.activeIndex ? Color.accentColor : Color.secondary.opacity(0.35))
                                            .frame(width: 5, height: 5)
                                        Text(stacked.item.displayTitle)
                                            .font(.caption2)
                                            .foregroundStyle(index == stack.activeIndex ? .primary : .secondary)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    controller.restoreWindow(id: stacked.id, in: slot)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("이 창만 복원")
                            }
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }

                HStack(spacing: 6) {
                    Button(isShown ? "숨기기" : "꺼내기") {
                        controller.toggleSlot(slot)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)

                    Button("복원") {
                        expandedSlots.remove(slot)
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
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isShown
                        ? Color.green.opacity(0.45)
                        : (count > 0 ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12)),
                    lineWidth: 1
                )
        )
    }

    private var shortcutGuideSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            shortcutRow(keys: controller.effectiveDropShortcut.displayString, description: "숨기기 · 숨긴 창/아이콘에서 해제")
            shortcutRow(keys: "아이콘 호버", description: "꺼내기 · 우클릭 시 스택 목록")
            shortcutRow(keys: controller.effectiveStackModifier.displayName, description: "꺼낸 창을 잡은 채 스택 전환")
            shortcutRow(keys: "클릭 / 이탈", description: "클릭 시 유지 · 바깥 클릭/이탈 시 숨김")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func shortcutRow(keys: String, description: String) -> some View {
        HStack(spacing: 8) {
            Text(keys)
                .font(.caption2.monospaced().weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.background, in: RoundedRectangle(cornerRadius: 4))
                .frame(width: 96, alignment: .center)
            Text(description)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 8) {
            if controller.totalHiddenCount > 0 {
                Button("모두 복원") {
                    expandedSlots.removeAll()
                    controller.restoreAllWindows()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button {
                onShowSettings()
            } label: {
                Label("설정...", systemImage: "gearshape")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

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
