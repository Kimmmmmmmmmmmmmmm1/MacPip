import CryptoKit
import Foundation
import Observation

struct LicensePayload: Codable, Equatable, Sendable {
    let holder: String
    let tier: String
    let issuedAt: String
}

@Observable
@MainActor
final class LicenseManager {
    nonisolated static let defaultPublicKeyBase64 = "l2b6E1X/0l5034Ek8y2Loi+qg/nF4Jj4RPsNG2F7lnA="
    static let sponsorsURL = URL(string: "https://github.com/sponsors/Kimmmmmmmmmmmmmmm1")!
    private static let licenseKeyDefaultsKey = "license.proKey"

    private let defaults: UserDefaults
    private let publicKeyBase64: String

    @ObservationIgnored
    var onChange: (() -> Void)?

    private(set) var isPro: Bool = false
    private(set) var holderName: String?
    private(set) var issuedAt: String?
    private(set) var errorMessage: String?

    init(
        defaults: UserDefaults = .standard,
        publicKeyBase64: String = LicenseManager.defaultPublicKeyBase64
    ) {
        self.defaults = defaults
        self.publicKeyBase64 = publicKeyBase64
        loadSavedLicense()
    }

    nonisolated static func verify(licenseKey: String, publicKeyBase64: String = defaultPublicKeyBase64) -> LicensePayload? {
        let trimmed = licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("MACPIP-") else {
            return nil
        }

        let body = String(trimmed.dropFirst("MACPIP-".count))
        let parts = body.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return nil
        }

        guard let payloadData = base64URLDecode(String(parts[0])),
              let signatureData = base64URLDecode(String(parts[1])),
              let publicKeyData = Data(base64Encoded: publicKeyBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData) else {
            return nil
        }

        guard publicKey.isValidSignature(signatureData, for: payloadData) else {
            return nil
        }

        guard let payload = try? JSONDecoder().decode(LicensePayload.self, from: payloadData),
              payload.tier.lowercased() == "pro",
              !payload.holder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        return payload
    }

    @discardableResult
    func activate(licenseKey: String) -> Bool {
        let trimmed = licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "라이선스 키를 입력해 주세요."
            return false
        }

        guard let payload = Self.verify(licenseKey: trimmed, publicKeyBase64: publicKeyBase64) else {
            errorMessage = "유효하지 않은 라이선스 키입니다."
            return false
        }

        defaults.set(trimmed, forKey: Self.licenseKeyDefaultsKey)
        isPro = true
        holderName = payload.holder
        issuedAt = payload.issuedAt
        errorMessage = nil
        onChange?()
        return true
    }

    func deactivate() {
        defaults.removeObject(forKey: Self.licenseKeyDefaultsKey)
        isPro = false
        holderName = nil
        issuedAt = nil
        errorMessage = nil
        onChange?()
    }

    func clearError() {
        errorMessage = nil
    }

    private func loadSavedLicense() {
        guard let saved = defaults.string(forKey: Self.licenseKeyDefaultsKey),
              let payload = Self.verify(licenseKey: saved, publicKeyBase64: publicKeyBase64) else {
            isPro = false
            holderName = nil
            issuedAt = nil
            return
        }

        isPro = true
        holderName = payload.holder
        issuedAt = payload.issuedAt
    }

    nonisolated private static func base64URLDecode(_ string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }
}
