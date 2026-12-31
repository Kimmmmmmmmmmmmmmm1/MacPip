#!/usr/bin/env swift
import CryptoKit
import Foundation

struct LicensePayload: Codable {
    let holder: String
    let tier: String
    let issuedAt: String
}

private func base64URLEncode(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

let fileManager = FileManager.default
let rootURL = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let secretsDir = rootURL.appendingPathComponent(".secrets", isDirectory: true)
let privateKeyURL = secretsDir.appendingPathComponent("license_private.key")

let args = Array(CommandLine.arguments.dropFirst())

func loadOrCreatePrivateKey() throws -> Curve25519.Signing.PrivateKey {
    if fileManager.fileExists(atPath: privateKeyURL.path) {
        let raw = try String(contentsOf: privateKeyURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: raw) else {
            throw NSError(domain: "issue-license", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid private key encoding"])
        }
        return try Curve25519.Signing.PrivateKey(rawRepresentation: data)
    }

    try fileManager.createDirectory(at: secretsDir, withIntermediateDirectories: true)
    let key = Curve25519.Signing.PrivateKey()
    let encoded = key.rawRepresentation.base64EncodedString()
    try encoded.write(to: privateKeyURL, atomically: true, encoding: .utf8)
    try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: privateKeyURL.path)
    return key
}

if args.contains("--generate-keys") {
    let privateKey = try loadOrCreatePrivateKey()
    let publicKeyBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
    print("PRIVATE_KEY_PATH=\(privateKeyURL.path)")
    print("PUBLIC_KEY_BASE64=\(publicKeyBase64)")
} else if let holderIndex = args.firstIndex(of: "--holder"), holderIndex + 1 < args.count {
    let holder = args[holderIndex + 1].trimmingCharacters(in: .whitespacesAndNewlines)
    guard !holder.isEmpty else {
        fputs("Error: holder name cannot be empty\n", stderr)
        exit(1)
    }
    guard fileManager.fileExists(atPath: privateKeyURL.path) else {
        fputs("Error: private key not found. Run with --generate-keys first.\n", stderr)
        exit(1)
    }

    let privateKey = try loadOrCreatePrivateKey()
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .iso8601)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"

    let payload = LicensePayload(
        holder: holder,
        tier: "pro",
        issuedAt: formatter.string(from: Date())
    )

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let payloadData = try encoder.encode(payload)
    let signatureData = try privateKey.signature(for: payloadData)

    let token = "MACPIP-\(base64URLEncode(payloadData)).\(base64URLEncode(signatureData))"
    print(token)
} else {
    fputs("""
    Usage:
      swift scripts/issue-license.swift --generate-keys
      swift scripts/issue-license.swift --holder <github-username-or-name>
    \n
    """, stderr)
    exit(1)
}
