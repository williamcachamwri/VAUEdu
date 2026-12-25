import Foundation

/// On-device CAPTCHA OCR for `sv.vau.edu.vn` using the bundled quantized LCTC model.
public enum SVCaptchaSolver: Sendable {
    private static let engine: CaptchaOCR? = try? CaptchaOCR(
        resourceName: "captcha_lite",
        ext: "bin",
        bundle: .module
    )

    public static func solve(imageData: Data) -> String? {
        guard let engine, !imageData.isEmpty else { return nil }
        let result = try? engine.recognize(imageData: imageData, alphanumeric: true, expectedLength: 4)
        let text = result?.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .filter { $0.isLetter || $0.isNumber } ?? ""
        guard text.count == 4 else { return nil }
        return text
    }
}
