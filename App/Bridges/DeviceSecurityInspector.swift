import Darwin
import Foundation
import os
import UIKit
import VAUCore

nonisolated struct DeviceSecurityInspector: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "DeviceSecurityInspector"
    )

    // Matches the 11 filesystem indicators checked by the reference iOS binary.
    private static let suspiciousPaths: [String] = [
        "/Applications/Cydia.app",
        "/Applications/Sileo.app",
        "/Applications/Zebra.app",
        "/Library/MobileSubstrate/MobileSubstrate.dylib",
        "/bin/bash",
        "/usr/sbin/sshd",
        "/etc/apt",
        "/private/var/lib/apt/",
        "/private/var/lib/cydia",
        "/usr/bin/ssh",
        "/var/jb",
    ]

    private static let suspiciousSchemes: [(name: String, urlString: String)] = [
        ("cydia", "cydia://package/com.example.package"),
        ("sileo", "sileo://package/com.example.package"),
    ]

    func inspect(strictMode: Bool) async -> DeviceSecurityReport {
        var findings: [SecurityFinding] = []
        let fileManager = FileManager.default

        for (index, path) in Self.suspiciousPaths.enumerated() {
            if fileManager.fileExists(atPath: path) || access(path, F_OK) == 0 {
                findings.append(
                    SecurityFinding(
                        id: "jb-path-\(index)",
                        kind: .jailbreakPath,
                        severity: .blocking,
                        detail: path
                    )
                )
            }
        }

        let schemeFindings = await MainActor.run { () -> [SecurityFinding] in
            var matched: [SecurityFinding] = []
            for entry in Self.suspiciousSchemes {
                guard let url = URL(string: entry.urlString) else { continue }
                if UIApplication.shared.canOpenURL(url) {
                    matched.append(
                        SecurityFinding(
                            id: "jb-scheme-\(entry.name)",
                            kind: .suspiciousURLScheme,
                            severity: .blocking,
                            detail: "\(entry.name)://"
                        )
                    )
                }
            }
            return matched
        }
        findings.append(contentsOf: schemeFindings)

        if probePrivateSandboxWritable() {
            findings.append(
                SecurityFinding(
                    id: "jb-sandbox-write",
                    kind: .sandboxWriteViolation,
                    severity: .blocking,
                    detail: "/private writable outside app container"
                )
            )
        }

        if !findings.isEmpty {
            Self.logger.notice("Device security inspection recorded \(findings.count, privacy: .public) finding(s) (strict=\(strictMode, privacy: .public))")
        }

        return DeviceSecurityReport(
            findings: findings,
            isStrictBlockingEnabled: strictMode
        )
    }

    private func probePrivateSandboxWritable() -> Bool {
        let probePath = "/private/vaa-security-\(UUID().uuidString)"
        let probeURL = URL(fileURLWithPath: probePath)
        do {
            try Data("probe".utf8).write(to: probeURL, options: .atomic)
            try? FileManager.default.removeItem(at: probeURL)
            return true
        } catch {
            return false
        }
    }
}
