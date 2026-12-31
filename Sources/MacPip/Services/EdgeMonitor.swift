import AppKit
import CoreGraphics

@MainActor
final class EdgeMonitor {
    private struct CachedScreen {
        let frame: NSRect
        let frameCG: CGRect
        let allowedSides: Set<SideEdge>
    }

    private let edgeThreshold: CGFloat = 2.0
    var dwellDuration: TimeInterval = 0.15
    private let minMoveInterval: CFTimeInterval = 1.0 / 60.0

    private var mouseMoveMonitor: Any?
    private var leftClickMonitor: Any?
    private var leftDragMonitor: Any?
    private var leftUpMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var cachedScreens: [CachedScreen] = []
    private var cachedPrimaryScreenHeight: CGFloat = 0
    private var dwellTimer: Timer?
    private var pendingSlot: HideSlot?
    private var hasTriggeredSlot: HideSlot?
    private var lastMouseMoveDispatchTime: CFTimeInterval = 0
    private var lastMouseDragDispatchTime: CFTimeInterval = 0

    /// Returns whether hovering on `slot` should start the dwell timer.
    var shouldTriggerForSlot: ((HideSlot) -> Bool)?

    /// Called after the mouse stays on a slot's edge for at least 0.15s.
    var onEdgeDwellTriggered: ((HideSlot) -> Void)?

    /// Called on global leftMouseDown with the click location in Quartz/AX coordinates.
    var onOutsideClick: ((CGPoint) -> Void)?

    /// Called on global mouseMoved with the cursor location in Quartz/AX coordinates.
    var onMouseMoved: ((CGPoint) -> Void)?

    /// Called on global leftMouseDragged with the cursor location in Quartz/AX coordinates.
    var onMouseDragged: ((CGPoint) -> Void)?

    /// Called on global leftMouseUp with the cursor location in Quartz/AX coordinates.
    var onLeftMouseUp: ((CGPoint) -> Void)?

    var isRunning: Bool {
        mouseMoveMonitor != nil
    }

    func start() {
        stop()
        refreshScreenCache()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.refreshScreenCache()
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.refreshScreenCache()
                }
            }
        }

        mouseMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handleMouseMoved()
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.handleMouseMoved()
                }
            }
        }

        leftClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            let appKitPoint = NSEvent.mouseLocation
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handleLeftMouseDown(at: appKitPoint)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.handleLeftMouseDown(at: appKitPoint)
                }
            }
        }

        leftDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            let appKitPoint = NSEvent.mouseLocation
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handleMouseDragged(at: appKitPoint)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.handleMouseDragged(at: appKitPoint)
                }
            }
        }

        leftUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            let appKitPoint = NSEvent.mouseLocation
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.onLeftMouseUp?(self.appKitToCG(appKitPoint))
                }
            } else {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.onLeftMouseUp?(self.appKitToCG(appKitPoint))
                }
            }
        }
    }

    func stop() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let mouseMoveMonitor {
            NSEvent.removeMonitor(mouseMoveMonitor)
            self.mouseMoveMonitor = nil
        }
        if let leftClickMonitor {
            NSEvent.removeMonitor(leftClickMonitor)
            self.leftClickMonitor = nil
        }
        if let leftDragMonitor {
            NSEvent.removeMonitor(leftDragMonitor)
            self.leftDragMonitor = nil
        }
        if let leftUpMonitor {
            NSEvent.removeMonitor(leftUpMonitor)
            self.leftUpMonitor = nil
        }
        cancelDwellTimer()
        hasTriggeredSlot = nil
    }

    private func refreshScreenCache() {
        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 0
        cachedPrimaryScreenHeight = primaryHeight
        let allFrames = screens.map(\.frame)
        cachedScreens = screens.map { screen in
            let rect = screen.frame
            let frameCG = CGRect(
                x: rect.origin.x,
                y: primaryHeight - (rect.origin.y + rect.size.height),
                width: rect.size.width,
                height: rect.size.height
            )
            return CachedScreen(
                frame: rect,
                frameCG: frameCG,
                allowedSides: CoordinateConverter.allowedSides(for: rect, in: allFrames)
            )
        }
    }

    private func appKitToCG(_ point: NSPoint) -> CGPoint {
        CGPoint(x: point.x, y: cachedPrimaryScreenHeight - point.y)
    }

    private func slot(at location: NSPoint) -> HideSlot? {
        guard let screen = cachedScreens.first(where: { $0.frame.contains(location) })
            ?? cachedScreens.first else {
            return nil
        }
        let frame = screen.frame
        guard location.y >= frame.minY && location.y <= frame.maxY else {
            return nil
        }

        let side: SideEdge
        if screen.allowedSides.contains(.left) && location.x <= frame.minX + edgeThreshold {
            side = .left
        } else if screen.allowedSides.contains(.right) && location.x >= frame.maxX - edgeThreshold {
            side = .right
        } else {
            return nil
        }

        let cgY = appKitToCG(location).y
        let band = HideSlot.band(forCGY: cgY, in: screen.frameCG)
        return HideSlot(side: side, band: band)
    }

    private func handleMouseDragged(at appKitPoint: NSPoint) {
        let now = CACurrentMediaTime()
        guard now - lastMouseDragDispatchTime >= minMoveInterval else { return }
        lastMouseDragDispatchTime = now
        onMouseDragged?(appKitToCG(appKitPoint))
    }

    private func handleMouseMoved() {
        let now = CACurrentMediaTime()
        guard (now - lastMouseMoveDispatchTime) >= minMoveInterval else {
            return
        }
        lastMouseMoveDispatchTime = now

        let location = NSEvent.mouseLocation
        onMouseMoved?(appKitToCG(location))

        guard let currentSlot = slot(at: location),
              shouldTriggerForSlot?(currentSlot) == true else {
            cancelDwellTimer()
            hasTriggeredSlot = nil
            return
        }

        if hasTriggeredSlot == currentSlot {
            return
        }

        if pendingSlot == currentSlot, dwellTimer != nil {
            return
        }

        cancelDwellTimer()
        pendingSlot = currentSlot
        hasTriggeredSlot = nil

        let timer = Timer(timeInterval: dwellDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleDwellTimerFired(expectedSlot: currentSlot)
            }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        dwellTimer = timer
    }

    private func handleDwellTimerFired(expectedSlot: HideSlot) {
        dwellTimer = nil
        pendingSlot = nil

        let location = NSEvent.mouseLocation
        guard let currentSlot = slot(at: location),
              currentSlot == expectedSlot,
              shouldTriggerForSlot?(currentSlot) == true else {
            return
        }

        hasTriggeredSlot = currentSlot
        onEdgeDwellTriggered?(currentSlot)
    }

    private func handleLeftMouseDown(at appKitPoint: NSPoint) {
        let cgPoint = appKitToCG(appKitPoint)
        onOutsideClick?(cgPoint)
    }

    private func cancelDwellTimer() {
        dwellTimer?.invalidate()
        dwellTimer = nil
        pendingSlot = nil
    }
}
