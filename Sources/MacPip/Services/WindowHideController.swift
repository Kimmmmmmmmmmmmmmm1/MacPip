import AppKit
import ApplicationServices
import Observation

@Observable
@MainActor
final class WindowHideController {
    private struct WindowAnimation {
        let window: AXUIElement
        let start: CGPoint
        let end: CGPoint
        let startTime: CFTimeInterval
        let duration: TimeInterval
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

    private let accessibilityService = AccessibilityService()
    private let edgeMonitor = EdgeMonitor()
    private let hotkeyManager = HotkeyManager()
    private let overlayManager = FloatingSlotOverlayManager()
    private let dropOverlayManager = DropZoneOverlayManager()

    private var dropSession: DropSession?
    private var lastDropPositionUpdateTime: CFTimeInterval = 0
    private var cachedShownWindowFrame: CGRect?
    private var lastShownFrameFetchTime: CFTimeInterval = 0
    private var activeAnimations: [String: WindowAnimation] = [:]
    private var animationTimer: Timer?
    private var mouseLeaveTimer: Timer?
    private var previousFrontmostApp: NSRunningApplication?
    private var trustPollTimer: Timer?
    private var workspaceObserver: NSObjectProtocol?
    private var activateObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?

    private let revealMargin: CGFloat = 12.0
    private let revealDuration: TimeInterval = 0.26
    private let hideDuration: TimeInterval = 0.24
    private let animationFrameInterval: TimeInterval = 1.0 / 60.0
    private let dropMoveMinInterval: CFTimeInterval = 0.016
    private let shownFrameCacheDuration: CFTimeInterval = 0.25

    init() {
        configureEdgeMonitor()
        configureHotkeyManager()
        configureOverlayManager()
        configureObservers()
        refreshTrustState()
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

        if granted {
            stopTrustPolling()
            if !hotkeyManager.isRunning {
                let started = hotkeyManager.start()
                if !started {
                    statusMessage = "전역 단축키 감지를 시작하지 못했습니다. 손쉬운 사용 권한을 다시 확인해 주세요."
                }
            }
            pruneAllInvalidWindows()
            syncOverlays()
            updateEdgeMonitorActivity()
            if statusMessage?.contains("손쉬운 사용") == true && hotkeyManager.isRunning {
                statusMessage = nil
            }
        } else {
            edgeMonitor.stop()
            hotkeyManager.stop()
            overlayManager.hideAll()
            dropOverlayManager.hide()
            dropSession = nil
            isShownWindowPinnedOpen = false
            startTrustPolling()
        }
    }

    private func updateEdgeMonitorActivity() {
        let shouldRun = isAccessibilityGranted && (totalHiddenCount > 0 || isDropModeActive)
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

        guard let focused = accessibilityService.focusedWindow() else {
            return false
        }

        guard let screen = CoordinateConverter.screen(containingCGRect: focused.frame)
            ?? NSScreen.screens.first else {
            return false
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
        let cursorCG = CoordinateConverter.appKitToCG(NSEvent.mouseLocation)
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

        dropOverlayManager.show(slots: slots, draggingAppName: focused.appName, activeScreen: screen)
        let hovered = dropOverlayManager.updateHover(atCGPoint: cursorCG)
        dropSession?.hoveredTarget = hovered
        updateEdgeMonitorActivity()
        statusMessage = "\(focused.appName) · 좌/우 6구역 중 하나에 놓으세요 (ESC 취소)"
        return true
    }

    private func handleDropPointerMove(at cgPoint: CGPoint) {
        guard var session = dropSession else { return }
        session.hoveredTarget = dropOverlayManager.updateHover(atCGPoint: cgPoint)
        dropSession = session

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
        statusMessage = count > 1
            ? "\(session.window.appName) → \(targetSlot.displayName) 스택 (\(count)개)"
            : "\(session.window.appName) → \(targetSlot.displayName)에 숨김"

        animateWindow(
            id: stacked.id,
            window: session.window.axWindow,
            from: currentFrame.origin,
            to: endOrigin,
            duration: hideDuration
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
                    self.concealWindow(stacked)
                }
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
                x: existingSlot.revealedX(for: session.originalFrame.width, in: visibleCG, margin: revealMargin),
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
            duration: revealDuration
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

    func revealSlot(_ slot: HideSlot) {
        pruneInvalidWindows(in: slot)
        guard let active = slots[slot]?.activeWindow else {
            return
        }

        if let otherSlot = shownSlot, otherSlot != slot {
            hideShownSlot(restorePreviousApp: false)
        }

        cancelMouseLeaveTimer()
        isShownWindowPinnedOpen = false

        if let frontApp = NSWorkspace.shared.frontmostApplication,
           frontApp.processIdentifier != active.item.pid,
           frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousFrontmostApp = frontApp
        }

        shownSlot = slot
        statusMessage = nil
        syncOverlays()

        let wasConcealed = isWindowConcealed(active)
        unconcealWindow(active)

        let visibleCG = CoordinateConverter.appKitToCG(active.visibleFrameAppKit)
        let screenCG = CoordinateConverter.appKitToCG(active.screenFrameAppKit)
        let currentFrame = accessibilityService.frame(of: active.item.axWindow) ?? active.originalFrame
        let targetOrigin = CGPoint(
            x: slot.revealedX(for: currentFrame.width, in: visibleCG, margin: revealMargin),
            y: slot.targetY(for: currentFrame.height, in: visibleCG)
        )
        let edgeOrigin = CGPoint(
            x: slot.hiddenX(for: currentFrame.width, in: screenCG),
            y: targetOrigin.y
        )
        let startOrigin = wasConcealed
            ? edgeOrigin
            : (accessibilityService.position(of: active.item.axWindow) ?? edgeOrigin)

        if wasConcealed {
            accessibilityService.setPosition(startOrigin, of: active.item.axWindow)
        }

        let expectedShownFrame = CGRect(origin: targetOrigin, size: currentFrame.size)
        cachedShownWindowFrame = expectedShownFrame
        lastShownFrameFetchTime = CACurrentMediaTime()

        // Raise and activate BEFORE animating so the slide-in is visible above other windows.
        accessibilityService.raiseAndActivate(window: active.item.axWindow, pid: active.item.pid)
        animateWindow(
            id: active.id,
            window: active.item.axWindow,
            from: startOrigin,
            to: targetOrigin,
            duration: revealDuration
        ) { [weak self] in
            guard let self, self.shownSlot == slot else { return }
            self.cachedShownWindowFrame = self.accessibilityService.frame(of: active.item.axWindow) ?? expectedShownFrame
            self.lastShownFrameFetchTime = CACurrentMediaTime()
            let cgPoint = CoordinateConverter.appKitToCG(NSEvent.mouseLocation)
            self.evaluateMouseLeave(at: cgPoint)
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
                self.concealWindow(oldWindow)
            }
        }

        // Unconceal and slide new window smoothly in from the slot edge.
        unconcealWindow(newWindow)
        let newScreenCG = CoordinateConverter.appKitToCG(newWindow.screenFrameAppKit)
        let newVisibleCG = CoordinateConverter.appKitToCG(newWindow.visibleFrameAppKit)
        let newFrame = accessibilityService.frame(of: newWindow.item.axWindow) ?? newWindow.originalFrame
        let targetY = slot.targetY(for: newFrame.height, in: newVisibleCG)
        let startOrigin = CGPoint(
            x: slot.hiddenX(for: newFrame.width, in: newScreenCG),
            y: targetY
        )
        let endOrigin = CGPoint(
            x: slot.revealedX(for: newFrame.width, in: newVisibleCG, margin: revealMargin),
            y: targetY
        )

        let expectedShownFrame = CGRect(origin: endOrigin, size: newFrame.size)
        cachedShownWindowFrame = expectedShownFrame
        lastShownFrameFetchTime = CACurrentMediaTime()

        accessibilityService.setPosition(startOrigin, of: newWindow.item.axWindow)
        accessibilityService.raiseAndActivate(window: newWindow.item.axWindow, pid: newWindow.item.pid)
        animateWindow(
            id: newWindow.id,
            window: newWindow.item.axWindow,
            from: startOrigin,
            to: endOrigin,
            duration: revealDuration
        ) { [weak self] in
            guard let self, self.shownSlot == slot else { return }
            self.cachedShownWindowFrame = self.accessibilityService.frame(of: newWindow.item.axWindow) ?? expectedShownFrame
            self.lastShownFrameFetchTime = CACurrentMediaTime()
        }

        statusMessage = "\(slot.displayName) 스택 \(newIndex + 1)/\(count): \(newWindow.item.appName)"
        syncOverlays()
        return true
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
        statusMessage = "\(slot.displayName) 슬롯 창을 복원했습니다."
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
            let timer = Timer(timeInterval: 0.15, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleMouseLeaveTimerFired()
                }
            }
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
            guard let self, self.isAccessibilityGranted else { return }
            self.revealSlot(slot)
        }
    }

    private func syncOverlays() {
        guard isAccessibilityGranted else {
            overlayManager.hideAll()
            return
        }
        overlayManager.sync(slots: slots, shownSlot: shownSlot)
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
                guard let self,
                      let activatedPID,
                      let slot = self.shownSlot,
                      self.isShownWindowPinnedOpen,
                      let active = self.slots[slot]?.activeWindow else {
                    return
                }

                let ownPID = ProcessInfo.processInfo.processIdentifier
                if activatedPID != active.item.pid && activatedPID != ownPID {
                    self.hideShownSlot(restorePreviousApp: false)
                }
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
                self?.cancelMouseLeaveTimer()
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
                if accessibilityService.isValid(window: stacked.item.axWindow, pid: stacked.item.pid),
                   accessibilityService.isSameWindow(stacked.item.axWindow, element) {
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
            statusMessage = "종료된 앱의 창을 스택에서 제거했습니다."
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
            duration: hideDuration,
            completion: completion
        )
    }

    // MARK: - 120Hz Multi-Window Animation Engine

    private func animateWindow(
        id: String,
        window: AXUIElement,
        from start: CGPoint,
        to end: CGPoint,
        duration: TimeInterval,
        completion: (() -> Void)? = nil
    ) {
        activeAnimations[id] = WindowAnimation(
            window: window,
            start: start,
            end: end,
            startTime: CACurrentMediaTime(),
            duration: duration,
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

        for (id, anim) in activeAnimations {
            let elapsed = now - anim.startTime
            let progress = min(max(elapsed / anim.duration, 0.0), 1.0)
            // Quartic ease-out for silky smooth deceleration
            let eased = 1.0 - pow(1.0 - progress, 4.0)

            let point = CGPoint(
                x: anim.start.x + (anim.end.x - anim.start.x) * eased,
                y: anim.start.y + (anim.end.y - anim.start.y) * eased
            )
            accessibilityService.setPosition(point, of: anim.window)

            if progress >= 1.0 {
                completed.append((id, anim.completion))
            }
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
        trustPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.accessibilityService.isTrusted(prompt: false) {
                    self.refreshTrustState()
                }
            }
        }
    }

    private func stopTrustPolling() {
        trustPollTimer?.invalidate()
        trustPollTimer = nil
    }
}
