import AppKit
import CoreGraphics

@MainActor
final class EdgeMonitor {
    private let edgeThreshold: CGFloat = 2.0
    private let dwellDuration: TimeInterval = 0.15
    private let minMoveInterval: CFTimeInterval = 1.0 / 60.0

    private var mouseMoveMonitor: Any?
    private var leftClickMonitor: Any?
    private var leftDragMonitor: Any?
    private var leftUpMonitor: Any?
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

        mouseMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved()
            }
        }

        leftClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            let appKitPoint = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.handleLeftMouseDown(at: appKitPoint)
            }
        }

        leftDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            let appKitPoint = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = CACurrentMediaTime()
                guard now - self.lastMouseDragDispatchTime >= self.minMoveInterval else { return }
                self.lastMouseDragDispatchTime = now
                self.onMouseDragged?(CoordinateConverter.appKitToCG(appKitPoint))
            }
        }

        leftUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            let appKitPoint = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.onLeftMouseUp?(CoordinateConverter.appKitToCG(appKitPoint))
            }
        }
    }

    func stop() {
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

    private func slot(at location: NSPoint) -> HideSlot? {
        guard let screen = CoordinateConverter.screen(containingAppKitPoint: location) else {
            return nil
        }
        let frame = screen.frame
        guard location.y >= frame.minY && location.y <= frame.maxY else {
            return nil
        }

        let allowedSides = CoordinateConverter.allowedSides(for: screen)
        let side: SideEdge
        if allowedSides.contains(.left) && location.x <= frame.minX + edgeThreshold {
            side = .left
        } else if allowedSides.contains(.right) && location.x >= frame.maxX - edgeThreshold {
            side = .right
        } else {
            return nil
        }

        let screenCG = CoordinateConverter.appKitToCG(frame)
        let cgY = CoordinateConverter.appKitToCG(location).y
        let band = HideSlot.band(forCGY: cgY, in: screenCG)
        return HideSlot(side: side, band: band)
    }

    private func handleMouseMoved() {
        let now = CACurrentMediaTime()
        let shouldDispatchMove = (now - lastMouseMoveDispatchTime) >= minMoveInterval
        if shouldDispatchMove {
            lastMouseMoveDispatchTime = now
        }

        let location = NSEvent.mouseLocation
        if shouldDispatchMove {
            onMouseMoved?(CoordinateConverter.appKitToCG(location))
        }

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
        let cgPoint = CoordinateConverter.appKitToCG(appKitPoint)
        onOutsideClick?(cgPoint)
    }

    private func cancelDwellTimer() {
        dwellTimer?.invalidate()
        dwellTimer = nil
        pendingSlot = nil
    }
}
