import AppKit
import CoreGraphics

enum CoordinateConverter {
    /// Primary screen height in AppKit coordinates.
    /// Always uses `NSScreen.screens.first` (origin 0,0), never `NSScreen.main`.
    static var primaryScreenHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    /// Converts an AppKit screen rect (bottom-left origin) to Quartz/AX rect (top-left origin).
    static func appKitToCG(_ rect: NSRect) -> CGRect {
        let height = primaryScreenHeight
        return CGRect(
            x: rect.origin.x,
            y: height - (rect.origin.y + rect.size.height),
            width: rect.size.width,
            height: rect.size.height
        )
    }

    /// Converts an AppKit screen point (bottom-left origin) to Quartz/AX point (top-left origin).
    static func appKitToCG(_ point: NSPoint) -> CGPoint {
        CGPoint(
            x: point.x,
            y: primaryScreenHeight - point.y
        )
    }

    /// Finds the screen with the largest intersection with the given CG/AX rect.
    static func screen(containingCGRect rect: CGRect) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        var bestScreen: NSScreen?
        var bestArea: CGFloat = 0

        for screen in screens {
            let screenCG = appKitToCG(screen.frame)
            let intersection = screenCG.intersection(rect)
            if !intersection.isNull && !intersection.isEmpty {
                let area = intersection.width * intersection.height
                if area > bestArea {
                    bestArea = area
                    bestScreen = screen
                }
            }
        }

        if let bestScreen {
            return bestScreen
        }

        let center = CGPoint(x: rect.midX, y: rect.midY)
        return screens.min { lhs, rhs in
            let lc = appKitToCG(lhs.frame)
            let rc = appKitToCG(rhs.frame)
            return hypot(lc.midX - center.x, lc.midY - center.y)
                < hypot(rc.midX - center.x, rc.midY - center.y)
        }
    }

    /// Finds the screen containing the given AppKit point.
    static func screen(containingAppKitPoint point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.screens.first
    }

    /// Returns outer screen edges that do not border another monitor.
    /// - 1 monitor: `[.left, .right]`
    /// - 2 monitors: left monitor `[.left]`, right monitor `[.right]`
    /// - 3+ monitors: leftmost `[.left]`, rightmost `[.right]`, middle monitors `[]`
    static func allowedSides(for frame: CGRect, in allFrames: [CGRect]) -> Set<SideEdge> {
        var allowed: Set<SideEdge> = [.left, .right]

        for other in allFrames where other != frame {
            let overlapsVertically = other.maxY > frame.minY + 1
                && other.minY < frame.maxY - 1
            guard overlapsVertically else { continue }

            if other.midX < frame.minX {
                allowed.remove(.left)
            }
            if other.midX > frame.maxX {
                allowed.remove(.right)
            }
        }

        return allowed
    }

    static func allowedSides(for screen: NSScreen, in screens: [NSScreen] = NSScreen.screens) -> Set<SideEdge> {
        allowedSides(for: screen.frame, in: screens.map(\.frame))
    }

    /// Finds an outer screen that exposes `side`, falling back to the primary screen.
    static func screen(forOuterSide side: SideEdge, in screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        screens.first { allowedSides(for: $0, in: screens).contains(side) } ?? screens.first
    }
}
