import CoreGraphics
import Foundation

enum SideEdge: String, CaseIterable, Hashable, Codable, Sendable {
    case left
    case right
}

enum VerticalBand: Int, CaseIterable, Hashable, Codable, Sendable {
    case top = 0
    case middle = 1
    case bottom = 2
}

enum StackDirection: Sendable {
    case previous
    case next
}

struct HideSlot: Hashable, Identifiable, Codable, Sendable {
    let side: SideEdge
    let band: VerticalBand

    var id: String {
        "\(side.rawValue)-\(band.rawValue)"
    }

    var displayName: String {
        let sideLabel = side == .left ? "좌" : "우"
        let bandLabel: String
        switch band {
        case .top: bandLabel = "상단"
        case .middle: bandLabel = "중단"
        case .bottom: bandLabel = "하단"
        }
        return "\(sideLabel) · \(bandLabel)"
    }

    static let allSlots: [HideSlot] = {
        var result: [HideSlot] = []
        for band in VerticalBand.allCases {
            for side in SideEdge.allCases {
                result.append(HideSlot(side: side, band: band))
            }
        }
        return result
    }()

    func anchorPoint(in screenCG: CGRect) -> CGPoint {
        let x: CGFloat = (side == .left) ? screenCG.minX : screenCG.maxX
        let y = screenCG.minY + screenCG.height * ((CGFloat(band.rawValue) + 0.5) / 3.0)
        return CGPoint(x: x, y: y)
    }

    static func nearest(to windowCGFrame: CGRect, in screenCG: CGRect) -> HideSlot {
        let center = CGPoint(x: windowCGFrame.midX, y: windowCGFrame.midY)
        return allSlots.min { lhs, rhs in
            let la = lhs.anchorPoint(in: screenCG)
            let ra = rhs.anchorPoint(in: screenCG)
            return hypot(la.x - center.x, la.y - center.y) < hypot(ra.x - center.x, ra.y - center.y)
        } ?? HideSlot(side: .right, band: .middle)
    }

    static func band(forCGY y: CGFloat, in screenCG: CGRect) -> VerticalBand {
        guard screenCG.height > 0 else { return .middle }
        let ratio = (y - screenCG.minY) / screenCG.height
        if ratio < 1.0 / 3.0 {
            return .top
        } else if ratio < 2.0 / 3.0 {
            return .middle
        } else {
            return .bottom
        }
    }

    func targetY(for windowHeight: CGFloat, in visibleCG: CGRect) -> CGFloat {
        let bandCenterY = visibleCG.minY + visibleCG.height * ((CGFloat(band.rawValue) + 0.5) / 3.0)
        let desiredY = bandCenterY - (windowHeight / 2.0)
        let maxY = max(visibleCG.minY, visibleCG.maxY - windowHeight)
        return min(max(desiredY, visibleCG.minY), maxY)
    }

    func hiddenX(for windowWidth: CGFloat, in screenCG: CGRect) -> CGFloat {
        let shadowOffset: CGFloat = 24.0
        switch side {
        case .left:
            return screenCG.minX - windowWidth - shadowOffset
        case .right:
            return screenCG.maxX + shadowOffset
        }
    }

    func revealedX(for windowWidth: CGFloat, in visibleCG: CGRect, margin: CGFloat) -> CGFloat {
        switch side {
        case .left:
            return visibleCG.minX + margin
        case .right:
            return max(visibleCG.minX, visibleCG.maxX - windowWidth - margin)
        }
    }
}
