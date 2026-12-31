import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = WindowHideController()
    let onboardingController = OnboardingWindowController()
    let settingsController = SettingsWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard
        if let bundleID = Bundle.main.bundleIdentifier {
            let currentPID = ProcessInfo.processInfo.processIdentifier
            let duplicates = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != currentPID && !$0.isTerminated }
            if !duplicates.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        controller.start()

        if !controller.isAccessibilityGranted {
            _ = AccessibilityService().isTrusted(prompt: true)
            onboardingController.show(controller: controller)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.restoreAllWindows()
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
            MenuBarContentView(
                controller: appDelegate.controller,
                onShowSettings: {
                    appDelegate.settingsController.show(
                        controller: appDelegate.controller,
                        onShowOnboarding: {
                            appDelegate.onboardingController.show(controller: appDelegate.controller)
                        }
                    )
                }
            )
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarIconName: String {
        if appDelegate.controller.settings.isPaused {
            return "pause.circle"
        }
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
