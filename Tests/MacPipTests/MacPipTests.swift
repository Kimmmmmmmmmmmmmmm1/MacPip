import CoreGraphics
import CryptoKit
import Foundation
import Testing
@testable import MacPip

struct MacPipTests {
    private let screenCG = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func hideSlotNearestPicksExpectedCorner() {
        let topLeft = CGRect(x: 100, y: 80, width: 200, height: 200)
        #expect(HideSlot.nearest(to: topLeft, in: screenCG) == HideSlot(side: .left, band: .top))

        let middleRight = CGRect(x: 1180, y: 380, width: 200, height: 180)
        #expect(HideSlot.nearest(to: middleRight, in: screenCG) == HideSlot(side: .right, band: .middle))

        let bottomLeft = CGRect(x: 40, y: 700, width: 240, height: 160)
        #expect(HideSlot.nearest(to: bottomLeft, in: screenCG) == HideSlot(side: .left, band: .bottom))
    }

    @Test func hideSlotBandMapsVerticalThirds() {
        #expect(HideSlot.band(forCGY: 0, in: screenCG) == .top)
        #expect(HideSlot.band(forCGY: 299, in: screenCG) == .top)
        #expect(HideSlot.band(forCGY: 300, in: screenCG) == .middle)
        #expect(HideSlot.band(forCGY: 599, in: screenCG) == .middle)
        #expect(HideSlot.band(forCGY: 600, in: screenCG) == .bottom)
        #expect(HideSlot.band(forCGY: 899, in: screenCG) == .bottom)
    }

    @Test func hideSlotHiddenAndRevealedPositions() {
        let leftSlot = HideSlot(side: .left, band: .middle)
        let rightSlot = HideSlot(side: .right, band: .middle)

        #expect(leftSlot.hiddenX(for: 400, in: screenCG) == -424)
        #expect(rightSlot.hiddenX(for: 400, in: screenCG) == 1464)

        let visibleCG = CGRect(x: 0, y: 24, width: 1440, height: 876)
        #expect(leftSlot.revealedX(for: 400, in: visibleCG, margin: 12) == 12)
        #expect(rightSlot.revealedX(for: 400, in: visibleCG, margin: 12) == 1028)
    }

    @Test func hideSlotTargetYClampsInsideVisibleRect() {
        let visibleCG = CGRect(x: 0, y: 25, width: 1440, height: 850)
        let topSlot = HideSlot(side: .left, band: .top)
        let bottomSlot = HideSlot(side: .right, band: .bottom)

        let topY = topSlot.targetY(for: 600, in: visibleCG)
        #expect(topY == visibleCG.minY)

        let bottomY = bottomSlot.targetY(for: 600, in: visibleCG)
        #expect(bottomY == visibleCG.maxY - 600)
    }

    @Test func allowedSidesSingleMonitor() {
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(CoordinateConverter.allowedSides(for: main, in: [main]) == [.left, .right])
    }

    @Test func allowedSidesTwoHorizontalMonitors() {
        let left = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let all = [left, right]

        #expect(CoordinateConverter.allowedSides(for: left, in: all) == [.left])
        #expect(CoordinateConverter.allowedSides(for: right, in: all) == [.right])
    }

    @Test func allowedSidesThreeHorizontalMonitors() {
        let left = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let center = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 1440, y: 0, width: 1440, height: 900)
        let all = [left, center, right]

        #expect(CoordinateConverter.allowedSides(for: left, in: all) == [.left])
        #expect(CoordinateConverter.allowedSides(for: center, in: all).isEmpty)
        #expect(CoordinateConverter.allowedSides(for: right, in: all) == [.right])
    }

    @Test func allowedSidesTwoVerticalMonitors() {
        let bottom = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let top = CGRect(x: 0, y: 900, width: 1440, height: 900)
        let all = [bottom, top]

        #expect(CoordinateConverter.allowedSides(for: bottom, in: all) == [.left, .right])
        #expect(CoordinateConverter.allowedSides(for: top, in: all) == [.left, .right])
    }

    @Test func shortcutBindingDisplayStrings() {
        let cmdShift = ShortcutBinding.defaultDropShortcut
        #expect(cmdShift.displayString == "⇧ + ⌘")

        let cmdShiftH = ShortcutBinding(keyCode: 4, modifiersRaw: CGEventFlags([.maskCommand, .maskShift]).rawValue)
        #expect(cmdShiftH.displayString == "⇧ + ⌘ + H")

        let optSpace = ShortcutBinding(keyCode: 49, modifiersRaw: CGEventFlags([.maskAlternate]).rawValue)
        #expect(optSpace.displayString == "⌥ + Space")
    }

    @Test func licenseVerificationValidTamperedWrongKeyMalformed() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKeyBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()

        let payload = LicensePayload(holder: "Kimmmmmmmmmmmmmmm1", tier: "pro", issuedAt: "2026-12-31")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payloadData = try encoder.encode(payload)
        let signatureData = try privateKey.signature(for: payloadData)

        func b64url(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }

        let validKey = "MACPIP-\(b64url(payloadData)).\(b64url(signatureData))"
        let verified = LicenseManager.verify(licenseKey: validKey, publicKeyBase64: publicKeyBase64)
        #expect(verified == payload)

        // Tampered payload should fail signature check
        let tamperedPayload = LicensePayload(holder: "attacker", tier: "pro", issuedAt: "2026-12-31")
        let tamperedData = try encoder.encode(tamperedPayload)
        let tamperedKey = "MACPIP-\(b64url(tamperedData)).\(b64url(signatureData))"
        #expect(LicenseManager.verify(licenseKey: tamperedKey, publicKeyBase64: publicKeyBase64) == nil)

        // Wrong public key should fail
        let otherKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(LicenseManager.verify(licenseKey: validKey, publicKeyBase64: otherKey) == nil)

        // Malformed strings should fail
        #expect(LicenseManager.verify(licenseKey: "INVALID-KEY", publicKeyBase64: publicKeyBase64) == nil)
        #expect(LicenseManager.verify(licenseKey: "MACPIP-onlyonepart", publicKeyBase64: publicKeyBase64) == nil)
    }

    @Test func hideSlotAndAppSlotRuleCodableRoundTrip() throws {
        let slot = HideSlot(side: .left, band: .bottom)
        let encodedSlot = try JSONEncoder().encode(slot)
        let decodedSlot = try JSONDecoder().decode(HideSlot.self, from: encodedSlot)
        #expect(decodedSlot == slot)

        let rule = AppSlotRule(bundleID: "com.apple.Terminal", appName: "Terminal", slot: slot)
        let encodedRule = try JSONEncoder().encode(rule)
        let decodedRule = try JSONDecoder().decode(AppSlotRule.self, from: encodedRule)
        #expect(decodedRule == rule)
    }

    @MainActor
    @Test func appSettingsSlotRulesAndStylePersistence() {
        let suiteName = "com.macpip.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Failed to create isolated UserDefaults suite")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.appSlotRules.isEmpty)
        #expect(settings.autoStashRuleAppsOnShortcut == true)
        #expect(settings.miniIconStyle == .iconOnly)
        #expect(settings.stackBadgeStyle == .accent)

        // Add & update rules
        let rightTop = HideSlot(side: .right, band: .top)
        let leftBottom = HideSlot(side: .left, band: .bottom)
        settings.setSlotRule(bundleID: "com.spotify.client", appName: "Spotify", slot: rightTop)
        settings.setSlotRule(bundleID: "com.kakao.KakaoTalkMac", appName: "KakaoTalk", slot: leftBottom)
        #expect(settings.appSlotRules.map(\.appName) == ["KakaoTalk", "Spotify"])
        #expect(settings.slotRule(for: "com.spotify.client")?.slot == rightTop)

        // Update existing rule's slot
        let rightBottom = HideSlot(side: .right, band: .bottom)
        settings.setSlotRule(bundleID: "com.spotify.client", appName: "Spotify", slot: rightBottom)
        #expect(settings.appSlotRules.count == 2)
        #expect(settings.slotRule(for: "com.spotify.client")?.slot == rightBottom)

        // Update styles and auto-stash toggle
        settings.miniIconStyle = .pillTab
        settings.stackBadgeStyle = .monochrome
        settings.autoStashRuleAppsOnShortcut = false

        // Verify persistence across new instance
        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.appSlotRules == settings.appSlotRules)
        #expect(reloaded.miniIconStyle == .pillTab)
        #expect(reloaded.stackBadgeStyle == .monochrome)
        #expect(reloaded.autoStashRuleAppsOnShortcut == false)

        // Remove rule
        reloaded.removeSlotRule(bundleID: "com.kakao.KakaoTalkMac")
        #expect(reloaded.slotRule(for: "com.kakao.KakaoTalkMac") == nil)
        #expect(reloaded.appSlotRules.count == 1)

        // Reset defaults preserves appSlotRules but resets style & toggle
        reloaded.resetToDefaults()
        #expect(reloaded.autoStashRuleAppsOnShortcut == true)
        #expect(reloaded.miniIconStyle == .iconOnly)
        #expect(reloaded.stackBadgeStyle == .accent)
        #expect(reloaded.appSlotRules.count == 1)
    }

    @Test func windowTweenCurvesMatchExpectedBounds() {
        #expect(WindowTween.evaluate(.springOut, progress: 0.0) == 0.0)
        #expect(WindowTween.evaluate(.springOut, progress: 1.0) == 1.0)
        let midSpring = WindowTween.evaluate(.springOut, progress: 0.5)
        #expect(midSpring > 1.0 && midSpring < 1.04)

        #expect(WindowTween.evaluate(.easeIn, progress: 0.0) == 0.0)
        #expect(WindowTween.evaluate(.easeIn, progress: 1.0) == 1.0)
        #expect(WindowTween.evaluate(.easeIn, progress: 0.25) < 0.25)
        #expect(WindowTween.evaluate(.easeIn, progress: 0.5) < 0.5)
    }

    @Test func miniIconAndBadgeStyleCodableRoundTrip() throws {
        for style in MiniIconStyle.allCases {
            #expect(!style.displayName.isEmpty)
            let data = try JSONEncoder().encode(style)
            let decoded = try JSONDecoder().decode(MiniIconStyle.self, from: data)
            #expect(decoded == style)
        }

        for badgeStyle in StackBadgeStyle.allCases {
            #expect(!badgeStyle.displayName.isEmpty)
            let data = try JSONEncoder().encode(badgeStyle)
            let decoded = try JSONDecoder().decode(StackBadgeStyle.self, from: data)
            #expect(decoded == badgeStyle)
        }
    }
}
