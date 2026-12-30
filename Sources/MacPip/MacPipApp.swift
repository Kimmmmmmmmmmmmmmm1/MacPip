import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = WindowHideController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller.start()

        if !controller.isAccessibilityGranted {
            showAccessibilityPermissionAlert()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.restoreAllWindows()
    }

    private func showAccessibilityPermissionAlert() {
        _ = AccessibilityService().isTrusted(prompt: true)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "손쉬운 사용(Accessibility) 권한이 필요합니다"
        alert.informativeText = """
        MacPip이 전역 단축키(⌘+Shift, ⌘+방향키)를 감지하고 창을 좌/우 슬롯으로 이동시키려면 손쉬운 사용 권한이 필요합니다.

        시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 MacPip을 허용해 주세요.
        """
        alert.addButton(withTitle: "시스템 설정 열기")
        alert.addButton(withTitle: "닫기")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            controller.openAccessibilitySettings()
        }
    }
}

@main
struct MacPipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra(
            "MacPip",
            systemImage: menuBarIconName
        ) {
            MenuBarContentView(controller: appDelegate.controller)
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarIconName: String {
        if appDelegate.controller.totalHiddenCount == 0 {
            return "sidebar.squares.right"
        }
        guard let slot = appDelegate.controller.shownSlot else {
            return "rectangle.split.2x1.fill"
        }
        return slot.side == .left
            ? "rectangle.lefthalf.inset.filled"
            : "rectangle.righthalf.inset.filled"
    }
}
