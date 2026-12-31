import AppKit
import SwiftUI

struct OnboardingWindowView: View {
    @Bindable var controller: WindowHideController
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            headerSection
            permissionStatusCard
            stepsSection
            Spacer(minLength: 0)
            actionButtons
        }
        .padding(24)
        .frame(width: 440, height: 420)
        .onAppear {
            controller.refreshTrustState()
        }
    }

    private var headerSection: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.16, green: 0.22, blue: 0.56), Color(red: 0.18, green: 0.54, blue: 0.92)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 56, height: 56)
                    .shadow(color: Color.accentColor.opacity(0.32), radius: 10, y: 4)

                Image(systemName: "sidebar.right")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Text("MacPip에 오신 것을 환영합니다")
                .font(.title3.weight(.bold))

            Text("자주 확인하는 창을 화면 바깥 모서리에 미니 아이콘으로 깔끔하게 숨겨두세요.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var permissionStatusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: controller.isAccessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 22))
                .foregroundStyle(controller.isAccessibilityGranted ? .green : .orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.isAccessibilityGranted ? "손쉬운 사용 권한 허용됨" : "손쉬운 사용 권한이 필요합니다")
                    .font(.subheadline.weight(.semibold))
                Text(
                    controller.isAccessibilityGranted
                        ? "단축키, 창 이동 및 가장자리 감지가 정상 작동합니다."
                        : "시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 MacPip을 허용해 주세요."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            (controller.isAccessibilityGranted ? Color.green : Color.orange).opacity(0.10),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    (controller.isAccessibilityGranted ? Color.green : Color.orange).opacity(0.28),
                    lineWidth: 1
                )
        )
    }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            stepRow(
                icon: "command",
                title: "⌘ + Shift 로 구역에 숨기기",
                subtitle: "활성 창이 작아지며 좌/우 외곽 드롭 구역이 나타납니다."
            )
            stepRow(
                icon: "cursorarrow.motionlines",
                title: "미니 아이콘 호버로 꺼내기",
                subtitle: "아이콘에 잠깐 올리면 부드럽게 나오고, 벗어나면 다시 숨겨집니다."
            )
            stepRow(
                icon: "square.stack.3d.up",
                title: "클릭 시 유지 · ⌘ + 방향키 스택 전환",
                subtitle: "창을 클릭하면 계속 열려 있고, 같은 구역에 쌓은 창을 빠르게 넘길 수 있습니다."
            )
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func stepRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24, height: 24)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            if !controller.isAccessibilityGranted {
                Button("권한 다시 확인") {
                    controller.refreshTrustState()
                }
                .buttonStyle(.bordered)
            }

            Spacer()

            if controller.isAccessibilityGranted {
                Button("시작하기") {
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            } else {
                Button("닫기") {
                    onClose()
                }
                .buttonStyle(.bordered)

                Button("시스템 설정 열기") {
                    controller.openAccessibilitySettings()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

@MainActor
final class OnboardingWindowController {
    private var window: NSWindow?

    func show(controller: WindowHideController) {
        if let existing = window {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = OnboardingWindowView(controller: controller) { [weak self] in
            self?.close()
        }
        let hostingController = NSHostingController(rootView: view)
        let newWindow = NSWindow(contentViewController: hostingController)
        newWindow.title = "MacPip 시작하기"
        newWindow.styleMask = [.titled, .closable]
        newWindow.isReleasedWhenClosed = false
        newWindow.center()
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()

        self.window = newWindow
    }

    func close() {
        window?.close()
        window = nil
    }
}
