import CoreImage
import Foundation
import os
import UIKit

nonisolated struct QRCodeGeneratorBridge: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "QRCodeGeneratorBridge"
    )

    func generatePNGData(payload: String, pixelSize: Int) -> Data? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "--" else {
            return nil
        }

        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            Self.logger.error("CIQRCodeGenerator filter is unavailable")
            return nil
        }

        filter.setValue(Data(trimmed.utf8), forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else {
            Self.logger.error("CIQRCodeGenerator produced no output image")
            return nil
        }

        let targetSide = CGFloat(min(max(pixelSize, 128), 2048))
        let sourceWidth = max(outputImage.extent.width, 1)
        let sourceHeight = max(outputImage.extent.height, 1)
        let scale = max(1, floor(targetSide / max(sourceWidth, sourceHeight)))

        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            Self.logger.error("Failed to rasterize QR CGImage")
            return nil
        }

        return UIImage(cgImage: cgImage).pngData()
    }
}

@MainActor
final class ScreenBrightnessController {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "ScreenBrightnessController"
    )
    private static let qrBoostLevel: CGFloat = 0.92

    private var savedBrightness: CGFloat?

    func setBoost(enabled: Bool) {
        guard let screen = activeWindowScene()?.screen else {
            return
        }

        if enabled {
            if savedBrightness == nil {
                savedBrightness = screen.brightness
            }
            if screen.brightness < Self.qrBoostLevel {
                screen.brightness = Self.qrBoostLevel
            }
            Self.logger.debug("Enabled QR screen brightness boost")
        } else if let previous = savedBrightness {
            screen.brightness = previous
            savedBrightness = nil
            Self.logger.debug("Restored prior screen brightness")
        }
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }
}
