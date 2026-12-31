import AppKit
import ApplicationServices
import Observation

enum WindowTweenCurve: Sendable {
    case springOut
    case easeIn
}

enum WindowTween {
    static func evaluate(_ curve: WindowTweenCurve, progress: Double) -> Double {
        let t = min(max(progress, 0.0), 1.0)
        if t <= 0.0 { return 0.0 }
        if t >= 1.0 { return 1.0 }

        switch curve {
        case .springOut:
            let damping = 8.0
            let freq = 6.2
            let raw = 1.0 - exp(-damping * t) * cos(freq * t)
            let end = 1.0 - exp(-damping) * cos(freq)
            return raw / end
        case .easeIn:
            return pow(t, 2.4)
        }
    }
}

@Observable
@MainActor
final class WindowHideController {
    private struct WindowAnimation {
        let window: AXUIElement
        let start: CGPoint
        let end: CGPoint
        let startTime: CFTimeInterval
        let duration: TimeInterval
        let curve: WindowTweenCurve
        let stopOnClamp: Bool
        var lastClampedX: CGFloat?
        var frameCount: Int = 0
        let completion: (() -> Void)?
    }

    private struct DropSession {
        let window: WindowItem
        let originalFrame: CGRect
        let shrunkenSize: CGSize
        let screen: NSScreen
        let startedWithMouseDown: Bool
        let existingSlot: HideSlot?
        var hoveredTarget: (slot: HideSlot, screen: NSScreen)?
    }

    private(set) var isAccessibilityGranted = false
    private(set) var slots: [HideSlot: SlotStack] = Dictionary(
        uniqueKeysWithValues: HideSlot.allSlots.map { ($0, SlotStack()) }
    )
    private(set) var shownSlot: HideSlot?
    private(set) var isShownWindowPinnedOpen = false
    private(set) var statusMessage: String?

    var isDropModeActive: Bool {
        dropSession != nil
    }

    var totalHiddenCount: Int {
        slots.values.reduce(0) { $0 + $1.windows.count }
    }

    let settings = AppSettings()
    let licenseManager = LicenseManager()

    var isPro: Bool {
        licenseManager.isPro
    }

    var effectiveDropShortcut: ShortcutBinding {
        isPro ? settings.dropShortcut : .defaultDropShortcut
    }

    var effectiveStackModifier: StackModifierPreset {
        isPro ? settings.stackModifier : .command
    }

    var effectiveMiniIconStyle: MiniIconStyle {
        isPro ? settings.miniIconStyle : .iconOnly
    }

    var effectiveStackBadgeStyle: StackBadgeStyle {
        isPro ? settings.stackBadgeStyle : .accent
    }

    private let accessibilityService = AccessibilityService()
    private let edgeMonitor = EdgeMonitor()
    private let hotkeyManager = HotkeyManager()
    private let overlayManager = FloatingSlotOverlayManager()
    private let dropOverlayManager = DropZoneOverlayManager()
    private let stackHUD = StackHUDManager()

    private var dropSession: DropSession?
    private var lastDropPositionUpdateTime: CFTimeInterval = 0
    private var cachedShownWindowFrame: CGRect?
    private var lastShownFrameFetchTime: CFTimeInterval = 0
    private var activeAnimations: [String: WindowAnimation] = [:]
    private var animationTimer: Timer?
    private var mouseLeaveTimer: Timer?
    private var statusMessageTask: Task<Void, Never>?
    private var previousFrontmostApp: NSRunningApplication?
    private var trustPollTimer: Timer?
    private var workspaceObserver: NSObjectProtocol?
    private var activateObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?

    private var animationFrameInterval: TimeInterval {
        let maxFPS = NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60
        let clampedFPS = min(max(maxFPS, 60), 120)
        return 1.0 / Double(clampedFPS)
    }
    private let dropMoveMinInterval: CFTimeInterval = 0.016
    private let shownFrameCacheDuration: CFTimeInterval = 0.25

    init() {
        settings.onChange = { [weak self] in
            self?.applySettings()
        }
        licenseManager.onChange = { [weak self] in
            self?.applySettings()
        }
        edgeMonitor.dwellDuration = settings.hoverDelay
        configureEdgeMonitor()
        configureHotkeyManager()
        configureOverlayManager()
        configureObservers()
        applySettings()
        refreshTrustState()
    }

    private func applySettings() {
        edgeMonitor.dwellDuration = settings.hoverDelay
        hotkeyManager.dropShortcut = effectiveDropShortcut
        hotkeyManager.stackModifier = effectiveStackModifier
        if settings.isPaused && isDropModeActive {
            cancelDropSession()
        }
        updateHotkeyAndMonitorActivity()
        syncOverlays()
    }

    func setShortcutRecording(_ recording: Bool) {
        hotkeyManager.isRecordingShortcut = recording
    }

    func runningRegularApps() -> [ExcludedApp] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .compactMap { app -> ExcludedApp? in
                guard app.activationPolicy == .regular,
                      !app.isTerminated,
                      app.processIdentifier != ownPID,
                      let bundleID = app.bundleIdentifier,
                      !settings.isExcluded(bundleID: bundleID),
                      seen.insert(bundleID).inserted else {
                    return nil
                }
                return ExcludedApp(bundleID: bundleID, appName: app.localizedName ?? bundleID)
            }
            .sorted { $0.appName.localizedStandardCompare($1.appName) == .orderedAscending }
    }

    func runningAppsAvailableForSlotRules() -> [ExcludedApp] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .compactMap { app -> ExcludedApp? in
                guard app.activationPolicy == .regular,
                      !app.isTerminated,
                      app.processIdentifier != ownPID,
                      let bundleID = app.bundleIdentifier,
                      settings.slotRule(for: bundleID) == nil,
                      seen.insert(bundleID).inserted else {
                    return nil
                }
                return ExcludedApp(bundleID: bundleID, appName: app.localizedName ?? bundleID)
            }
            .sorted { $0.appName.localizedStandardCompare($1.appName) == .orderedAscending }
    }

    func start() {
        refreshTrustState()
        if !isAccessibilityGranted {
            startTrustPolling()
        }
    }

    func refreshTrustState() {
        let granted = accessibilityService.isTrusted(prompt: false)
        isAccessibilityGranted = granted
        settings.refreshLaunchAtLoginStatus()

        if granted {
            stopTrustPolling()
            updateHotkeyAndMonitorActivity()
            pruneAllInvalidWindows()
            syncOverlays()
            if statusMessage?.contains("손쉬운 사용") == true && (hotkeyManager.isRunning || settings.isPaused) {
                statusMessage = nil
            }
        } else {
            edgeMonitor.stop()
            hotkeyManager.stop()
            overlayManager.hideAll()
            dropOverlayManager.hide()
            stackHUD.hideImmediately()
            dropSession = nil
            isShownWindowPinnedOpen = false
            startTrustPolling()
        }
    }

    private func updateHotkeyAndMonitorActivity() {
        if isAccessibilityGranted && !settings.isPaused {
            if !hotkeyManager.isRunning {
                let started = hotkeyManager.start()
                if !started {
                    statusMessage = "전역 단축키 감지를 시작하지 못했습니다. 손쉬운 사용 권한을 다시 확인해 주세요."
                }
            }
        } else if hotkeyManager.isRunning {
            hotkeyManager.stop()
        }
        updateEdgeMonitorActivity()
    }

    private func updateEdgeMonitorActivity() {
        let shouldRun = isAccessibilityGranted && !settings.isPaused && (totalHiddenCount > 0 || isDropModeActive)
        if shouldRun {
            if !edgeMonitor.isRunning {
                edgeMonitor.start()
            }
        } else if edgeMonitor.isRunning {
            edgeMonitor.stop()
        }
    }

    func openAccessibilitySettings() {
        accessibilityService.openAccessibilitySettings()
    }

    func stack(for slot: HideSlot) -> SlotStack {
        slots[slot] ?? SlotStack()
    }

    // MARK: - Core Actions

    @discardableResult
    func beginDropSessionForFocusedWindow() -> Bool {
        guard isAccessibilityGranted else {
            statusMessage = "손쉬운 사용 권한이 필요합니다."
            return false
        }

        if dropSession != nil {
            cancelDropSession()
            return true
        }

        // Unhide the hidden window when pressing drop shortcut while pointing at its mini icon.
        let cursorAppKit = NSEvent.mouseLocation
        if let hoveredSlot = overlayManager.slot(atAppKitPoint: cursorAppKit),
           let active = slots[hoveredSlot]?.activeWindow {
            restoreWindow(id: active.id, in: hoveredSlot)
            HapticService.tap(enabled: settings.hapticFeedbackEnabled)
            showTransientStatus("\(active.item.appName) 숨기기 해제됨")
            return true
        }

        // Unhide the revealed hidden window when pressing drop shortcut while pointing at it.
        let cursorCG = CoordinateConverter.appKitToCG(cursorAppKit)
        if let slot = shownSlot,
           let active = slots[slot]?.activeWindow,
           (cachedShownWindowFrame ?? accessibilityService.frame(of: active.item.axWindow))?.contains(cursorCG) == true {
            restoreWindow(id: active.id, in: slot)
            HapticService.tap(enabled: settings.hapticFeedbackEnabled)
            showTransientStatus("\(active.item.appName) 숨기기 해제됨")
            return true
        }

        if isPro,
           settings.isExcluded(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) {
            return false
        }

        guard let focused = accessibilityService.focusedWindow() else {
            return false
        }

        // Unhide if the focused window is already tracked in a hidden slot.
        if let existing = findTrackedWindow(matching: focused.axWindow) {
            restoreWindow(id: existing.window.id, in: existing.slot)
            HapticService.tap(enabled: settings.hapticFeedbackEnabled)
            showTransientStatus("\(existing.window.item.appName) 숨기기 해제됨")
            return true
        }

        guard let screen = CoordinateConverter.screen(containingCGRect: focused.frame)
            ?? NSScreen.screens.first else {
            return false
        }

        if isPro,
           settings.autoStashRuleAppsOnShortcut,
           let rule = settings.slotRule(for: focused.bundleID) {
            let existingLocation = findTrackedWindow(matching: focused.axWindow)
            cancelAnimation(id: existingLocation?.window.id ?? focused.id)
            cancelMouseLeaveTimer()
            isShownWindowPinnedOpen = false
            let targetScreen = CoordinateConverter.screen(forOuterSide: rule.slot.side) ?? screen
            stashWindow(
                focused,
                into: rule.slot,
                on: targetScreen,
                statusText: "\(focused.appName) → \(rule.slot.displayName) 자동 수납"
            )
            HapticService.tap(enabled: settings.hapticFeedbackEnabled)
            return true
        }

        let existingLocation = findTrackedWindow(matching: focused.axWindow)
        let originalFrame = existingLocation?.window.originalFrame ?? focused.frame
        let existingSlot = existingLocation?.slot

        cancelAnimation(id: existingLocation?.window.id ?? focused.id)
        cancelMouseLeaveTimer()
        isShownWindowPinnedOpen = false
        overlayManager.hideAll()

        let startedWithMouseDown = (NSEvent.pressedMouseButtons & 1) != 0
        let targetSize = CGSize(width: 240, height: 240)
        accessibilityService.setSize(targetSize, of: focused.axWindow)

        let actualSize = accessibilityService.size(of: focused.axWindow) ?? targetSize
        let centeredOrigin = CGPoint(
            x: cursorCG.x - (actualSize.width / 2.0),
            y: cursorCG.y - (actualSize.height / 2.0)
        )
        accessibilityService.setPosition(centeredOrigin, of: focused.axWindow)

        dropSession = DropSession(
            window: focused,
            originalFrame: originalFrame,
            shrunkenSize: actualSize,
            screen: screen,
            startedWithMouseDown: startedWithMouseDown,
            existingSlot: existingSlot,
            hoveredTarget: nil
        )
        lastDropPositionUpdateTime = CACurrentMediaTime()

        dropOverlayManager.show(
            slots: slots,
            draggingAppName: focused.appName,
            draggingAppIcon: focused.appIcon,
            activeScreen: screen
        )
        let hovered = dropOverlayManager.updateHover(atCGPoint: cursorCG)
        dropSession?.hoveredTarget = hovered
        updateEdgeMonitorActivity()
        HapticService.tap(enabled: settings.hapticFeedbackEnabled)
        statusMessage = "\(focused.appName) · 좌/우 외곽 구역에 놓으세요 (ESC 취소)"
        return true
    }

    private func handleDropPointerMove(at cgPoint: CGPoint) {
        guard var session = dropSession else { return }
        let previousSlot = session.hoveredTarget?.slot
        let newTarget = dropOverlayManager.updateHover(atCGPoint: cgPoint)
        session.hoveredTarget = newTarget
        dropSession = session

        if newTarget?.slot != nil && newTarget?.slot != previousSlot {
            HapticService.tap(enabled: settings.hapticFeedbackEnabled)
        }

        if !session.startedWithMouseDown {
            let now = CACurrentMediaTime()
            guard now - lastDropPositionUpdateTime >= dropMoveMinInterval else { return }
            lastDropPositionUpdateTime = now

            let centeredOrigin = CGPoint(
                x: cgPoint.x - (session.shrunkenSize.width / 2.0),
                y: cgPoint.y - (session.shrunkenSize.height / 2.0)
            )
            accessibilityService.setPosition(centeredOrigin, of: session.window.axWindow)
        }
    }

    private func handleDropRelease(at cgPoint: CGPoint) {
        guard dropSession != nil else { return }
        if let target = dropOverlayManager.updateHover(atCGPoint: cgPoint) {
            commitDropSession(into: target.slot, on: target.screen)
        } else {
            cancelDropSession()
        }
    }

    private func commitDropSession(into targetSlot: HideSlot, on targetScreen: NSScreen) {
        guard let session = dropSession else { return }
        dropOverlayManager.hide()
        dropSession = nil

        if let existing = findTrackedWindow(matching: session.window.axWindow) {
            removeTrackedWindow(id: existing.window.id, from: existing.slot)
        }

        if shownSlot == targetSlot, let previousActive = slots[targetSlot]?.activeWindow {
            shownSlot = nil
            isShownWindowPinnedOpen = false
            animateHide(stacked: previousActive, in: targetSlot) { [weak self] in
                guard let self else { return }
                if self.shownSlot != targetSlot || self.slots[targetSlot]?.activeWindow?.id != previousActive.id {
                    self.recordHiddenOrigin(for: previousActive, in: targetSlot)
                    self.concealWindow(previousActive)
                }
            }
        }

        let stacked = StackedWindow(
            item: session.window,
            originalFrame: session.originalFrame,
            screenFrameAppKit: targetScreen.frame,
            visibleFrameAppKit: targetScreen.visibleFrame
        )
        appendWindow(stacked, to: targetSlot)
        updateEdgeMonitorActivity()

        let screenCG = CoordinateConverter.appKitToCG(targetScreen.frame)
        let visibleCG = CoordinateConverter.appKitToCG(targetScreen.visibleFrame)
        let currentFrame = accessibilityService.frame(of: session.window.axWindow) ?? session.originalFrame
        let endOrigin = CGPoint(
            x: targetSlot.hiddenX(for: currentFrame.width, in: screenCG),
            y: targetSlot.targetY(for: currentFrame.height, in: visibleCG)
        )

        let count = slots[targetSlot]?.windows.count ?? 1
        HapticService.tap(enabled: settings.hapticFeedbackEnabled)
        showTransientStatus(
            count > 1
                ? "\(session.window.appName) → \(targetSlot.displayName) 스택 (\(count)개)"
                : "\(session.window.appName) → \(targetSlot.displayName)에 숨김"
        )

        animateWindow(
            id: stacked.id,
            window: session.window.axWindow,
            from: currentFrame.origin,
            to: endOrigin,
            duration: settings.animationSpeed.hideDuration,
            curve: .easeIn,
            stopOnClamp: true
        ) { [weak self] in
            guard let self else { return }
            let stillHidden = self.shownSlot != targetSlot
                || self.slots[targetSlot]?.activeWindow?.id != stacked.id
            if self.accessibilityService.isValid(window: session.window.axWindow, pid: session.window.pid) {
                self.accessibilityService.setSize(session.originalFrame.size, of: session.window.axWindow)
                if stillHidden {
                    let finalOrigin = CGPoint(
                        x: targetSlot.hiddenX(for: session.originalFrame.width, in: screenCG),
                        y: targetSlot.targetY(for: session.originalFrame.height, in: visibleCG)
                    )
                    self.accessibilityService.setPosition(finalOrigin, of: session.window.axWindow)
                    self.recordHiddenOrigin(for: stacked, in: targetSlot)
                    self.concealWindow(stacked)
                }
            }
            self.syncOverlays()
        }
    }

    @discardableResult
    func autoStashAllRuleApps() -> Int {
        guard isAccessibilityGranted,
              isPro,
              !settings.isPaused,
              !settings.appSlotRules.isEmpty else {
            return 0
        }

        if isDropModeActive {
            cancelDropSession()
        }

        var stashedCount = 0
        for rule in settings.appSlotRules {
            let matchingApps = NSWorkspace.shared.runningApplications.filter {
                $0.bundleIdentifier == rule.bundleID && !$0.isTerminated && !$0.isHidden
            }
            for app in matchingApps {
                guard let window = accessibilityService.standardWindow(for: app) else {
                    continue
                }
                if let existing = findTrackedWindow(matching: window.axWindow), existing.slot == rule.slot {
                    continue
                }
                guard let targetScreen = CoordinateConverter.screen(forOuterSide: rule.slot.side)
                    ?? CoordinateConverter.screen(containingCGRect: window.frame)
                    ?? NSScreen.screens.first else {
                    continue
                }
                stashWindow(window, into: rule.slot, on: targetScreen)
                stashedCount += 1
            }
        }

        if stashedCount > 0 {
            HapticService.tap(enabled: settings.hapticFeedbackEnabled)
            showTransientStatus("규칙에 따라 \(stashedCount)개 창을 자동 수납했습니다.")
        } else {
            showTransientStatus("자동 수납할 열린 창이 없습니다.")
        }
        return stashedCount
    }

    func toggleAppSlotRule(for window: StackedWindow, in slot: HideSlot) {
        guard isPro, let bundleID = window.item.bundleID else { return }
        if settings.slotRule(for: bundleID)?.slot == slot {
            settings.removeSlotRule(bundleID: bundleID)
            showTransientStatus("\(window.item.appName) 슬롯 규칙 해제됨")
        } else {
            settings.setSlotRule(bundleID: bundleID, appName: window.item.appName, slot: slot)
            showTransientStatus("\(window.item.appName) → \(slot.displayName) 규칙 저장됨")
        }
    }

    private func stashWindow(
        _ window: WindowItem,
        into targetSlot: HideSlot,
        on targetScreen: NSScreen,
        statusText: String? = nil
    ) {
        let existing = findTrackedWindow(matching: window.axWindow)
        let originalFrame = existing?.window.originalFrame ?? window.frame
        if let existing {
            removeTrackedWindow(id: existing.window.id, from: existing.slot)
        }

        if shownSlot == targetSlot, let previousActive = slots[targetSlot]?.activeWindow {
            shownSlot = nil
            isShownWindowPinnedOpen = false
            animateHide(stacked: previousActive, in: targetSlot) { [weak self] in
                guard let self else { return }
                if self.shownSlot != targetSlot || self.slots[targetSlot]?.activeWindow?.id != previousActive.id {
                    self.recordHiddenOrigin(for: previousActive, in: targetSlot)
                    self.concealWindow(previousActive)
                }
            }
        }

        let stacked = StackedWindow(
            item: window,
            originalFrame: originalFrame,
            screenFrameAppKit: targetScreen.frame,
            visibleFrameAppKit: targetScreen.visibleFrame
        )
        appendWindow(stacked, to: targetSlot)
        updateEdgeMonitorActivity()

        let screenCG = CoordinateConverter.appKitToCG(targetScreen.frame)
        let visibleCG = CoordinateConverter.appKitToCG(targetScreen.visibleFrame)
        let currentFrame = accessibilityService.frame(of: window.axWindow) ?? originalFrame
        let endOrigin = CGPoint(
            x: targetSlot.hiddenX(for: currentFrame.width, in: screenCG),
            y: targetSlot.targetY(for: currentFrame.height, in: visibleCG)
        )

        if let statusText {
            showTransientStatus(statusText)
        } else {
            let count = slots[targetSlot]?.windows.count ?? 1
            showTransientStatus(
                count > 1
                    ? "\(window.appName) → \(targetSlot.displayName) 스택 (\(count)개)"
                    : "\(window.appName) → \(targetSlot.displayName)에 숨김"
            )
        }

        animateWindow(
            id: stacked.id,
            window: window.axWindow,
            from: currentFrame.origin,
            to: endOrigin,
            duration: settings.animationSpeed.hideDuration,
            curve: .easeIn,
            stopOnClamp: true
        ) { [weak self] in
            guard let self else { return }
            let stillHidden = self.shownSlot != targetSlot
                || self.slots[targetSlot]?.activeWindow?.id != stacked.id
            if stillHidden, self.accessibilityService.isValid(window: window.axWindow, pid: window.pid) {
                self.recordHiddenOrigin(for: stacked, in: targetSlot)
                self.concealWindow(stacked)
            }
            self.syncOverlays()
        }
    }

    func cancelDropSession() {
        guard let session = dropSession else { return }
        dropOverlayManager.hide()
        dropSession = nil
        updateEdgeMonitorActivity()
        statusMessage = nil

        guard accessibilityService.isValid(window: session.window.axWindow) else {
            syncOverlays()
            return
        }

        let startOrigin = accessibilityService.position(of: session.window.axWindow) ?? session.originalFrame.origin
        accessibilityService.setSize(session.originalFrame.size, of: session.window.axWindow)

        let targetOrigin: CGPoint
        if let existingSlot = session.existingSlot, shownSlot == existingSlot {
            let visibleCG = CoordinateConverter.appKitToCG(session.screen.visibleFrame)
            targetOrigin = CGPoint(
                x: existingSlot.revealedX(for: session.originalFrame.width, in: visibleCG, margin: CGFloat(settings.revealMargin)),
                y: existingSlot.targetY(for: session.originalFrame.height, in: visibleCG)
            )
        } else {
            targetOrigin = clampedOrigin(for: session.originalFrame, visibleAppKit: session.screen.visibleFrame)
        }

        animateWindow(
            id: session.window.id,
            window: session.window.axWindow,
            from: startOrigin,
            to: targetOrigin,
            duration: settings.animationSpeed.revealDuration
        ) { [weak self] in
            self?.syncOverlays()
        }
    }

    func toggleSlot(_ slot: HideSlot) {
        if shownSlot == slot {
            hideShownSlot()
        } else {
            revealSlot(slot)
        }
    }

    func revealSlot(_ slot: HideSlot, pinOpen: Bool = false) {
        pruneInvalidWindows(in: slot)
        guard let active = slots[slot]?.activeWindow else {
            return
        }

        if let otherSlot = shownSlot, otherSlot != slot {
            hideShownSlot(restorePreviousApp: false)
        }

        cancelMouseLeaveTimer()
        isShownWindowPinnedOpen = pinOpen

        if let frontApp = NSWorkspace.shared.frontmostApplication,
           frontApp.processIdentifier != active.item.pid,
           frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousFrontmostApp = frontApp
        }

        shownSlot = slot
        statusMessage = nil
        syncOverlays()

        let wasConcealed = isWindowConcealed(active)
        let visibleCG = CoordinateConverter.appKitToCG(active.visibleFrameAppKit)
        let screenCG = CoordinateConverter.appKitToCG(active.screenFrameAppKit)
        let size = active.originalFrame.size
        let targetOrigin = CGPoint(
            x: slot.revealedX(for: size.width, in: visibleCG, margin: CGFloat(settings.revealMargin)),
            y: slot.targetY(for: size.height, in: visibleCG)
        )
        let edgeOrigin = CGPoint(
            x: slot.hiddenX(for: size.width, in: screenCG),
            y: targetOrigin.y
        )

        let startOrigin: CGPoint
        if wasConcealed {
            if active.lastHiddenOrigin == nil {
                accessibilityService.setPosition(edgeOrigin, of: active.item.axWindow)
            }
            // Perform unhide and raise/activate back-to-back with zero intermediate AX IPC to avoid a flash.
            unconcealWindow(active)
            accessibilityService.raiseAndActivate(window: active.item.axWindow, pid: active.item.pid)
            startOrigin = active.lastHiddenOrigin ?? edgeOrigin
        } else {
            startOrigin = accessibilityService.position(of: active.item.axWindow) ?? edgeOrigin
            accessibilityService.raiseAndActivate(window: active.item.axWindow, pid: active.item.pid)
        }

        let expectedShownFrame = CGRect(origin: targetOrigin, size: size)
        cachedShownWindowFrame = expectedShownFrame
        lastShownFrameFetchTime = CACurrentMediaTime()

        animateWindow(
            id: active.id,
            window: active.item.axWindow,
            from: startOrigin,
            to: targetOrigin,
            duration: settings.animationSpeed.revealDuration,
            curve: .springOut
        ) { [weak self] in
            guard let self, self.shownSlot == slot else { return }
            self.cachedShownWindowFrame = self.accessibilityService.frame(of: active.item.axWindow) ?? expectedShownFrame
            self.lastShownFrameFetchTime = CACurrentMediaTime()
            if !self.isShownWindowPinnedOpen {
                let cgPoint = CoordinateConverter.appKitToCG(NSEvent.mouseLocation)
                self.evaluateMouseLeave(at: cgPoint)
            }
        }
    }

    func hideShownSlot(restorePreviousApp: Bool = false) {
        cancelMouseLeaveTimer()
        cachedShownWindowFrame = nil
        isShownWindowPinnedOpen = false

        guard let slot = shownSlot else {
            if restorePreviousApp {
                restorePreviousFrontmostApp()
            } else {
                previousFrontmostApp = nil
            }
            return
        }

        pruneInvalidWindows(in: slot)
        guard let active = slots[slot]?.activeWindow else {
            shownSlot = nil
            syncOverlays()
            if restorePreviousApp {
                restorePreviousFrontmostApp()
            } else {
                previousFrontmostApp = nil
            }
            return
        }

        shownSlot = nil
        animateHide(stacked: active, in: slot) { [weak self] in
            guard let self else { return }
            if self.shownSlot != slot || self.slots[slot]?.activeWindow?.id != active.id {
                self.recordHiddenOrigin(for: active, in: slot)
                self.concealWindow(active)
            }
            self.syncOverlays()
            if restorePreviousApp, self.shownSlot == nil {
                self.restorePreviousFrontmostApp()
            } else if !restorePreviousApp {
                self.previousFrontmostApp = nil
            }
        }
    }

    @discardableResult
    func cycleShownStack(direction: StackDirection) -> Bool {
        guard let slot = shownSlot else { return false }
        pruneInvalidWindows(in: slot)
        guard var stack = slots[slot], stack.windows.count > 1 else { return false }
        guard let oldWindow = stack.activeWindow else { return false }

        // Only intercept Cmd+Arrow while the user is focused on the revealed stacked window.
        guard let focused = accessibilityService.focusedWindow(),
              accessibilityService.isSameWindow(focused.axWindow, oldWindow.item.axWindow) else {
            return false
        }

        let count = stack.windows.count
        let oldIndex = min(max(stack.activeIndex, 0), count - 1)
        let newIndex: Int
        switch direction {
        case .next:
            newIndex = (oldIndex + 1) % count
        case .previous:
            newIndex = (oldIndex - 1 + count) % count
        }

        let newWindow = stack.windows[newIndex]
        stack.activeIndex = newIndex
        slots[slot] = stack

        // Slide old window smoothly back out and conceal it once offscreen.
        animateHide(stacked: oldWindow, in: slot) { [weak self] in
            guard let self else { return }
            if self.shownSlot != slot || self.slots[slot]?.activeWindow?.id != oldWindow.id {
                self.recordHiddenOrigin(for: oldWindow, in: slot)
                self.concealWindow(oldWindow)
            }
        }

        // Unconceal and slide new window smoothly in from the slot edge with zero IPC gap.
        let newScreenCG = CoordinateConverter.appKitToCG(newWindow.screenFrameAppKit)
        let newVisibleCG = CoordinateConverter.appKitToCG(newWindow.visibleFrameAppKit)
        let newSize = newWindow.originalFrame.size
        let targetY = slot.targetY(for: newSize.height, in: newVisibleCG)
        let edgeOrigin = CGPoint(
            x: slot.hiddenX(for: newSize.width, in: newScreenCG),
            y: targetY
        )
        let endOrigin = CGPoint(
            x: slot.revealedX(for: newSize.width, in: newVisibleCG, margin: CGFloat(settings.revealMargin)),
            y: targetY
        )

        if newWindow.lastHiddenOrigin == nil {
            accessibilityService.setPosition(edgeOrigin, of: newWindow.item.axWindow)
        }
        unconcealWindow(newWindow)
        accessibilityService.raiseAndActivate(window: newWindow.item.axWindow, pid: newWindow.item.pid)
        let actualStart = newWindow.lastHiddenOrigin ?? edgeOrigin

        let expectedShownFrame = CGRect(origin: endOrigin, size: newSize)
        cachedShownWindowFrame = expectedShownFrame
        lastShownFrameFetchTime = CACurrentMediaTime()

        animateWindow(
            id: newWindow.id,
            window: newWindow.item.axWindow,
            from: actualStart,
            to: endOrigin,
            duration: settings.animationSpeed.revealDuration,
            curve: .springOut
        ) { [weak self] in
            guard let self, self.shownSlot == slot else { return }
            self.cachedShownWindowFrame = self.accessibilityService.frame(of: newWindow.item.axWindow) ?? expectedShownFrame
            self.lastShownFrameFetchTime = CACurrentMediaTime()
        }

        HapticService.tap(enabled: settings.hapticFeedbackEnabled)
        let hudScreen = NSScreen.screens.first(where: { $0.frame == newWindow.screenFrameAppKit })
            ?? CoordinateConverter.screen(forOuterSide: slot.side)
            ?? NSScreen.screens.first
        if let hudScreen {
            stackHUD.show(
                item: newWindow.item,
                slot: slot,
                activeIndex: newIndex,
                totalCount: count,
                on: hudScreen
            )
        }

        showTransientStatus("\(slot.displayName) 스택 \(newIndex + 1)/\(count): \(newWindow.item.appName)")
        syncOverlays()
        return true
    }

    func selectAndRevealWindow(id: String, in slot: HideSlot) {
        pruneInvalidWindows(in: slot)
        guard var stack = slots[slot],
              let targetIndex = stack.windows.firstIndex(where: { $0.id == id }) else {
            return
        }

        if shownSlot == slot,
           let oldWindow = stack.activeWindow,
           oldWindow.id != id {
            animateHide(stacked: oldWindow, in: slot) { [weak self] in
                guard let self else { return }
                if self.shownSlot != slot || self.slots[slot]?.activeWindow?.id != oldWindow.id {
                    self.recordHiddenOrigin(for: oldWindow, in: slot)
                    self.concealWindow(oldWindow)
                }
            }
        }

        stack.activeIndex = targetIndex
        slots[slot] = stack
        revealSlot(slot)
    }

    func restoreWindow(id: String, in slot: HideSlot) {
        guard let stack = slots[slot],
              let index = stack.windows.firstIndex(where: { $0.id == id }) else {
            return
        }

        let target = stack.windows[index]
        cancelAnimation(id: target.id)
        removeTrackedWindow(id: target.id, from: slot)
        syncOverlays()
        updateEdgeMonitorActivity()

        if accessibilityService.isValid(window: target.item.axWindow, pid: target.item.pid) {
            unconcealWindow(target)
            let clamped = clampedOrigin(for: target.originalFrame, visibleAppKit: target.visibleFrameAppKit)
            accessibilityService.setPosition(clamped, of: target.item.axWindow)
            accessibilityService.raiseAndActivate(window: target.item.axWindow, pid: target.item.pid)
        }
    }

    func restoreSlot(_ slot: HideSlot) {
        guard let stack = slots[slot], !stack.windows.isEmpty else { return }

        if shownSlot == slot {
            cancelMouseLeaveTimer()
            shownSlot = nil
            isShownWindowPinnedOpen = false
            cachedShownWindowFrame = nil
            previousFrontmostApp = nil
        }

        for stacked in stack.windows {
            cancelAnimation(id: stacked.id)
            if accessibilityService.isValid(window: stacked.item.axWindow, pid: stacked.item.pid) {
                unconcealWindow(stacked)
                let clamped = clampedOrigin(for: stacked.originalFrame, visibleAppKit: stacked.visibleFrameAppKit)
                accessibilityService.setPosition(clamped, of: stacked.item.axWindow)
            }
        }

        if let last = stack.windows.last, accessibilityService.isValid(window: last.item.axWindow, pid: last.item.pid) {
            accessibilityService.raiseAndActivate(window: last.item.axWindow, pid: last.item.pid)
        }

        slots[slot] = SlotStack()
        syncOverlays()
        updateEdgeMonitorActivity()
        showTransientStatus("\(slot.displayName) 슬롯 창을 복원했습니다.")
    }

    func restoreAllWindows() {
        if let session = dropSession {
            dropOverlayManager.hide()
            dropSession = nil
            if accessibilityService.isValid(window: session.window.axWindow, pid: session.window.pid) {
                accessibilityService.setSize(session.originalFrame.size, of: session.window.axWindow)
                let clamped = clampedOrigin(for: session.originalFrame, visibleAppKit: session.screen.visibleFrame)
                accessibilityService.setPosition(clamped, of: session.window.axWindow)
            }
        }
        cancelMouseLeaveTimer()
        stopAllAnimations()
        shownSlot = nil
        isShownWindowPinnedOpen = false
        cachedShownWindowFrame = nil
        previousFrontmostApp = nil

        for slot in HideSlot.allSlots {
            guard let stack = slots[slot], !stack.windows.isEmpty else { continue }
            for stacked in stack.windows {
                if accessibilityService.isValid(window: stacked.item.axWindow, pid: stacked.item.pid) {
                    unconcealWindow(stacked)
                    let clamped = clampedOrigin(for: stacked.originalFrame, visibleAppKit: stacked.visibleFrameAppKit)
                    accessibilityService.setPosition(clamped, of: stacked.item.axWindow)
                }
            }
            slots[slot] = SlotStack()
        }
        overlayManager.hideAll()
        stackHUD.hideImmediately()
        updateEdgeMonitorActivity()
    }

    // MARK: - Private Setup

    private func configureEdgeMonitor() {
        edgeMonitor.shouldTriggerForSlot = { [weak self] slot in
            guard let self, self.isAccessibilityGranted, !self.isDropModeActive else { return false }
            guard let stack = self.slots[slot], !stack.windows.isEmpty else { return false }
            return self.shownSlot != slot
        }

        edgeMonitor.onEdgeDwellTriggered = { [weak self] slot in
            guard let self, self.isAccessibilityGranted, !self.isDropModeActive else { return }
            self.revealSlot(slot)
        }

        edgeMonitor.onOutsideClick = { [weak self] cgPoint in
            guard let self, self.isAccessibilityGranted else { return }

            if let session = self.dropSession {
                if !session.startedWithMouseDown {
                    self.handleDropRelease(at: cgPoint)
                }
                return
            }

            guard let slot = self.shownSlot else {
                return
            }

            self.pruneInvalidWindows(in: slot)
            guard let active = self.slots[slot]?.activeWindow else {
                self.cancelMouseLeaveTimer()
                self.shownSlot = nil
                self.isShownWindowPinnedOpen = false
                self.previousFrontmostApp = nil
                return
            }

            guard let currentFrame = self.accessibilityService.frame(of: active.item.axWindow) else {
                self.pruneInvalidWindows(in: slot)
                self.cancelMouseLeaveTimer()
                self.shownSlot = nil
                self.isShownWindowPinnedOpen = false
                self.previousFrontmostApp = nil
                return
            }

            if currentFrame.contains(cgPoint) {
                self.isShownWindowPinnedOpen = true
                self.cancelMouseLeaveTimer()
            } else {
                self.hideShownSlot(restorePreviousApp: false)
            }
        }

        edgeMonitor.onMouseMoved = { [weak self] cgPoint in
            guard let self, self.isAccessibilityGranted else { return }
            if self.isDropModeActive {
                self.handleDropPointerMove(at: cgPoint)
                return
            }
            self.evaluateMouseLeave(at: cgPoint)
        }

        edgeMonitor.onMouseDragged = { [weak self] cgPoint in
            guard let self, self.isAccessibilityGranted, self.isDropModeActive else { return }
            self.handleDropPointerMove(at: cgPoint)
        }

        edgeMonitor.onLeftMouseUp = { [weak self] cgPoint in
            guard let self, self.isAccessibilityGranted, self.isDropModeActive else { return }
            self.handleDropRelease(at: cgPoint)
        }
    }

    private func keepAliveRect(for windowFrame: CGRect, slot: HideSlot, screenCG: CGRect) -> CGRect {
        let padding: CGFloat = 8.0
        let minX: CGFloat
        let maxX: CGFloat
        switch slot.side {
        case .right:
            minX = windowFrame.minX - padding
            maxX = max(windowFrame.maxX + padding, screenCG.maxX + 4.0)
        case .left:
            minX = min(windowFrame.minX - padding, screenCG.minX - 4.0)
            maxX = windowFrame.maxX + padding
        }
        let minY = windowFrame.minY - padding
        let maxY = windowFrame.maxY + padding
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func evaluateMouseLeave(at cgPoint: CGPoint) {
        guard let slot = shownSlot else {
            cancelMouseLeaveTimer()
            return
        }

        if isShownWindowPinnedOpen {
            cancelMouseLeaveTimer()
            return
        }

        guard NSEvent.pressedMouseButtons == 0 else {
            cancelMouseLeaveTimer()
            return
        }

        guard let active = slots[slot]?.activeWindow else {
            cancelMouseLeaveTimer()
            shownSlot = nil
            isShownWindowPinnedOpen = false
            cachedShownWindowFrame = nil
            previousFrontmostApp = nil
            return
        }

        // Wait until the reveal slide-in animation completes before auto-hiding.
        if activeAnimations[active.id] != nil {
            return
        }

        let now = CACurrentMediaTime()
        let currentFrame: CGRect
        if let cached = cachedShownWindowFrame, now - lastShownFrameFetchTime < shownFrameCacheDuration {
            currentFrame = cached
        } else if let fetched = accessibilityService.frame(of: active.item.axWindow) {
            currentFrame = fetched
            cachedShownWindowFrame = fetched
            lastShownFrameFetchTime = now
        } else {
            cancelMouseLeaveTimer()
            pruneInvalidWindows(in: slot)
            shownSlot = nil
            isShownWindowPinnedOpen = false
            cachedShownWindowFrame = nil
            previousFrontmostApp = nil
            return
        }

        let screenCG = CoordinateConverter.appKitToCG(active.screenFrameAppKit)
        let aliveRect = keepAliveRect(for: currentFrame, slot: slot, screenCG: screenCG)

        if aliveRect.contains(cgPoint) {
            cancelMouseLeaveTimer()
        } else if mouseLeaveTimer == nil {
            let timer = Timer(timeInterval: settings.mouseLeaveDelay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleMouseLeaveTimerFired()
                }
            }
            timer.tolerance = 0.02
            RunLoop.main.add(timer, forMode: .common)
            mouseLeaveTimer = timer
        }
    }

    private func handleMouseLeaveTimerFired() {
        mouseLeaveTimer = nil

        guard !isShownWindowPinnedOpen,
              let slot = shownSlot,
              NSEvent.pressedMouseButtons == 0,
              let active = slots[slot]?.activeWindow,
              let currentFrame = accessibilityService.frame(of: active.item.axWindow) else {
            return
        }

        let cgPoint = CoordinateConverter.appKitToCG(NSEvent.mouseLocation)
        let screenCG = CoordinateConverter.appKitToCG(active.screenFrameAppKit)
        let aliveRect = keepAliveRect(for: currentFrame, slot: slot, screenCG: screenCG)

        if !aliveRect.contains(cgPoint) {
            hideShownSlot(restorePreviousApp: true)
        }
    }

    private func cancelMouseLeaveTimer() {
        mouseLeaveTimer?.invalidate()
        mouseLeaveTimer = nil
    }

    private func restorePreviousFrontmostApp() {
        if let app = previousFrontmostApp, !app.isTerminated {
            accessibilityService.activateApp(app)
        }
        previousFrontmostApp = nil
    }

    private func configureHotkeyManager() {
        hotkeyManager.dropShortcut = effectiveDropShortcut
        hotkeyManager.stackModifier = effectiveStackModifier

        hotkeyManager.shouldIgnoreFrontmostApp = { [weak self] in
            guard let self else { return false }
            if self.overlayManager.slot(atAppKitPoint: NSEvent.mouseLocation) != nil || self.shownSlot != nil {
                return false
            }
            guard self.isPro else { return false }
            return self.settings.isExcluded(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        }

        hotkeyManager.onHideFocusedWindow = { [weak self] in
            self?.beginDropSessionForFocusedWindow()
        }

        hotkeyManager.shouldSwallowCycleStack = { [weak self] in
            guard let self,
                  let slot = self.shownSlot,
                  let stack = self.slots[slot],
                  stack.windows.count > 1,
                  let active = stack.activeWindow,
                  let frontApp = NSWorkspace.shared.frontmostApplication else {
                return false
            }
            return frontApp.processIdentifier == active.item.pid
        }

        hotkeyManager.onCycleStack = { [weak self] direction in
            self?.cycleShownStack(direction: direction)
        }

        hotkeyManager.shouldSwallowCancelDropMode = { [weak self] in
            self?.isDropModeActive == true
        }

        hotkeyManager.onCancelDropMode = { [weak self] in
            self?.cancelDropSession()
        }
    }

    private func configureOverlayManager() {
        overlayManager.onRevealSlot = { [weak self] slot in
            guard let self, self.isAccessibilityGranted, !self.settings.isPaused else { return }
            self.revealSlot(slot)
        }
        overlayManager.onSelectWindow = { [weak self] windowID, slot in
            guard let self, self.isAccessibilityGranted else { return }
            self.selectAndRevealWindow(id: windowID, in: slot)
        }
        overlayManager.onRestoreSlot = { [weak self] slot in
            self?.restoreSlot(slot)
        }
        overlayManager.onRestoreAll = { [weak self] in
            self?.restoreAllWindows()
        }
        overlayManager.onToggleAppSlotRule = { [weak self] window, slot in
            self?.toggleAppSlotRule(for: window, in: slot)
        }
    }

    private func syncOverlays() {
        guard isAccessibilityGranted else {
            overlayManager.hideAll()
            return
        }
        overlayManager.sync(
            slots: slots,
            shownSlot: shownSlot,
            settings: settings,
            isPro: isPro,
            effectiveStyle: effectiveMiniIconStyle,
            effectiveBadgeStyle: effectiveStackBadgeStyle
        )
    }

    private func configureObservers() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let terminatedPID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            Task { @MainActor [weak self] in
                guard let self, let terminatedPID else { return }
                self.handleAppTerminated(pid: terminatedPID)
            }
        }

        activateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let activatedPID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            Task { @MainActor [weak self] in
                guard let self, let activatedPID else { return }

                let ownPID = ProcessInfo.processInfo.processIdentifier
                guard activatedPID != ownPID else { return }

                if let slot = self.shownSlot,
                   let active = self.slots[slot]?.activeWindow,
                   activatedPID != active.item.pid {
                    self.hideShownSlot(restorePreviousApp: false)
                }

                // Sync if a hidden app was brought forward via ⌥+Tab / ⌘+Tab / Dock.
                for slot in HideSlot.allSlots where slot != self.shownSlot {
                    guard let stack = self.slots[slot] else { continue }
                    if let index = stack.windows.firstIndex(where: {
                        $0.item.pid == activatedPID && !self.isWindowConcealed($0)
                    }) {
                        self.slots[slot]?.activeIndex = index
                        self.revealSlot(slot, pinOpen: true)
                        return
                    }
                }
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateHotkeyAndMonitorActivity()
                self.syncOverlays()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncOverlays()
            }
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restoreAllWindows()
                self?.dropOverlayManager.hide()
                self?.overlayManager.hideAll()
                self?.stackHUD.hideImmediately()
                self?.cancelMouseLeaveTimer()
                self?.statusMessageTask?.cancel()
                self?.statusMessageTask = nil
                self?.edgeMonitor.stop()
                self?.hotkeyManager.stop()
                self?.stopTrustPolling()
            }
        }
    }

    // MARK: - Slot Helpers

    private func isWindowConcealed(_ stacked: StackedWindow) -> Bool {
        if let app = NSRunningApplication(processIdentifier: stacked.item.pid), app.isHidden {
            return true
        }
        return accessibilityService.isMinimized(window: stacked.item.axWindow)
    }

    private func recordHiddenOrigin(for stacked: StackedWindow, in slot: HideSlot) {
        guard let origin = accessibilityService.position(of: stacked.item.axWindow),
              var stack = slots[slot],
              let index = stack.windows.firstIndex(where: { $0.id == stacked.id }) else {
            return
        }
        stack.windows[index].lastHiddenOrigin = origin
        slots[slot] = stack
    }

    private func concealWindow(_ stacked: StackedWindow) {
        if accessibilityService.windowCount(for: stacked.item.pid) <= 1 {
            accessibilityService.hideApp(pid: stacked.item.pid)
        } else {
            accessibilityService.setMinimized(true, of: stacked.item.axWindow)
        }
    }

    private func unconcealWindow(_ stacked: StackedWindow) {
        accessibilityService.unhideApp(pid: stacked.item.pid)
        if accessibilityService.isMinimized(window: stacked.item.axWindow) {
            accessibilityService.setMinimized(false, of: stacked.item.axWindow)
        }
    }

    private func findTrackedWindow(matching element: AXUIElement) -> (slot: HideSlot, window: StackedWindow)? {
        for slot in HideSlot.allSlots {
            guard let stack = slots[slot] else { continue }
            for stacked in stack.windows {
                if accessibilityService.isSameWindow(stacked.item.axWindow, element),
                   accessibilityService.isValid(window: stacked.item.axWindow, pid: stacked.item.pid) {
                    return (slot, stacked)
                }
            }
        }
        return nil
    }

    private func appendWindow(_ window: StackedWindow, to slot: HideSlot) {
        var stack = slots[slot] ?? SlotStack()
        stack.windows.append(window)
        stack.activeIndex = stack.windows.count - 1
        slots[slot] = stack
    }

    private func removeTrackedWindow(id: String, from slot: HideSlot) {
        guard var stack = slots[slot] else { return }
        stack.windows.removeAll { $0.id == id }
        if stack.windows.isEmpty {
            stack.activeIndex = 0
            if shownSlot == slot {
                shownSlot = nil
                isShownWindowPinnedOpen = false
            }
        } else {
            stack.activeIndex = min(stack.activeIndex, stack.windows.count - 1)
        }
        slots[slot] = stack
    }

    private func pruneInvalidWindows(in slot: HideSlot) {
        guard var stack = slots[slot], !stack.windows.isEmpty else { return }
        let originalCount = stack.windows.count
        let removedIDs = stack.windows
            .filter { !accessibilityService.isValid(window: $0.item.axWindow, pid: $0.item.pid) }
            .map(\.id)

        guard !removedIDs.isEmpty else { return }
        for id in removedIDs {
            cancelAnimation(id: id)
        }

        stack.windows.removeAll { removedIDs.contains($0.id) }
        if stack.windows.isEmpty {
            stack.activeIndex = 0
            if shownSlot == slot {
                shownSlot = nil
                isShownWindowPinnedOpen = false
            }
        } else if stack.windows.count != originalCount {
            stack.activeIndex = min(stack.activeIndex, stack.windows.count - 1)
        }
        slots[slot] = stack
        syncOverlays()
        updateEdgeMonitorActivity()
    }

    private func pruneAllInvalidWindows() {
        for slot in HideSlot.allSlots {
            pruneInvalidWindows(in: slot)
        }
    }

    private func handleAppTerminated(pid: pid_t) {
        var didRemove = false
        for slot in HideSlot.allSlots {
            guard var stack = slots[slot], !stack.windows.isEmpty else { continue }
            let removed = stack.windows.filter { $0.item.pid == pid }
            guard !removed.isEmpty else { continue }
            didRemove = true
            for item in removed {
                cancelAnimation(id: item.id)
            }
            stack.windows.removeAll { $0.item.pid == pid }
            if stack.windows.isEmpty {
                stack.activeIndex = 0
                if shownSlot == slot {
                    shownSlot = nil
                    isShownWindowPinnedOpen = false
                }
            } else {
                stack.activeIndex = min(stack.activeIndex, stack.windows.count - 1)
            }
            slots[slot] = stack
        }

        if didRemove {
            syncOverlays()
            updateEdgeMonitorActivity()
            showTransientStatus("종료된 앱의 창을 스택에서 제거했습니다.")
        }
    }

    private func showTransientStatus(_ message: String, duration: TimeInterval = 3.5) {
        statusMessageTask?.cancel()
        statusMessage = message
        let delayMs = max(Int((duration * 1000).rounded()), 500)
        statusMessageTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard let self, !Task.isCancelled else { return }
            if self.statusMessage == message {
                self.statusMessage = nil
            }
        }
    }

    private func clampedOrigin(for frame: CGRect, visibleAppKit: NSRect) -> CGPoint {
        let visibleCG = CoordinateConverter.appKitToCG(visibleAppKit)
        let maxX = max(visibleCG.minX, visibleCG.maxX - frame.width)
        let maxY = max(visibleCG.minY, visibleCG.maxY - frame.height)
        return CGPoint(
            x: min(max(frame.origin.x, visibleCG.minX), maxX),
            y: min(max(frame.origin.y, visibleCG.minY), maxY)
        )
    }

    private func animateHide(
        stacked: StackedWindow,
        in slot: HideSlot,
        from explicitStart: CGPoint? = nil,
        completion: (() -> Void)? = nil
    ) {
        let currentFrame = accessibilityService.frame(of: stacked.item.axWindow) ?? stacked.originalFrame
        let screenCG = CoordinateConverter.appKitToCG(stacked.screenFrameAppKit)
        let visibleCG = CoordinateConverter.appKitToCG(stacked.visibleFrameAppKit)
        let startOrigin = explicitStart ?? currentFrame.origin
        let endOrigin = CGPoint(
            x: slot.hiddenX(for: currentFrame.width, in: screenCG),
            y: slot.targetY(for: currentFrame.height, in: visibleCG)
        )

        animateWindow(
            id: stacked.id,
            window: stacked.item.axWindow,
            from: startOrigin,
            to: endOrigin,
            duration: settings.animationSpeed.hideDuration,
            curve: .easeIn,
            stopOnClamp: true,
            completion: completion
        )
    }

    // MARK: - Multi-Window Animation Engine

    private func animateWindow(
        id: String,
        window: AXUIElement,
        from start: CGPoint,
        to end: CGPoint,
        duration: TimeInterval,
        curve: WindowTweenCurve = .springOut,
        stopOnClamp: Bool = false,
        completion: (() -> Void)? = nil
    ) {
        activeAnimations[id] = WindowAnimation(
            window: window,
            start: start,
            end: end,
            startTime: CACurrentMediaTime(),
            duration: duration,
            curve: curve,
            stopOnClamp: stopOnClamp,
            lastClampedX: nil,
            frameCount: 0,
            completion: completion
        )
        ensureAnimationTimerRunning()
    }

    private func ensureAnimationTimerRunning() {
        guard animationTimer == nil else { return }
        let timer = Timer(timeInterval: animationFrameInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepAnimations()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    private func stepAnimations() {
        guard !activeAnimations.isEmpty else {
            stopAnimationTimer()
            return
        }

        let now = CACurrentMediaTime()
        var completed: [(String, (() -> Void)?)] = []
        var clampedUpdates: [String: CGFloat?] = [:]
        var frameCountUpdates: [String: Int] = [:]

        for (id, anim) in activeAnimations {
            let elapsed = now - anim.startTime
            let progress = min(max(elapsed / anim.duration, 0.0), 1.0)
            let eased = WindowTween.evaluate(anim.curve, progress: progress)
            let nextFrameCount = anim.frameCount + 1
            frameCountUpdates[id] = nextFrameCount

            let point = CGPoint(
                x: anim.start.x + (anim.end.x - anim.start.x) * eased,
                y: anim.start.y + (anim.end.y - anim.start.y) * eased
            )
            accessibilityService.setPosition(point, of: anim.window)

            var didClampFinish = false
            if anim.stopOnClamp && progress >= 0.25 && nextFrameCount % 3 == 0 {
                if let actualX = accessibilityService.position(of: anim.window)?.x,
                   abs(actualX - point.x) > 8.0 {
                    if let prevX = anim.lastClampedX, abs(actualX - prevX) < 1.0 {
                        didClampFinish = true
                    } else {
                        clampedUpdates[id] = actualX
                    }
                } else {
                    clampedUpdates[id] = .some(nil)
                }
            }

            if progress >= 1.0 || didClampFinish {
                completed.append((id, anim.completion))
            }
        }

        for (id, nextFrameCount) in frameCountUpdates {
            activeAnimations[id]?.frameCount = nextFrameCount
        }

        for (id, clampedX) in clampedUpdates {
            activeAnimations[id]?.lastClampedX = clampedX
        }

        for (id, completion) in completed {
            activeAnimations.removeValue(forKey: id)
            completion?()
        }

        if activeAnimations.isEmpty {
            stopAnimationTimer()
        }
    }

    private func cancelAnimation(id: String) {
        activeAnimations.removeValue(forKey: id)
        if activeAnimations.isEmpty {
            stopAnimationTimer()
        }
    }

    private func stopAllAnimations() {
        activeAnimations.removeAll()
        stopAnimationTimer()
    }

    private func stopAnimationTimer() {
        animationTimer?.invalidate()
        animationTimer = nil
    }

    // MARK: - Permission Polling

    private func startTrustPolling() {
        guard trustPollTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.accessibilityService.isTrusted(prompt: false) {
                    self.refreshTrustState()
                }
            }
        }
        timer.tolerance = 0.3
        trustPollTimer = timer
    }

    private func stopTrustPolling() {
        trustPollTimer?.invalidate()
        trustPollTimer = nil
    }
}
