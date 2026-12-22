import Foundation
import os
import UIKit
import VAUFeatures
import WebKit

@MainActor
final class VaaFileBridgeHandler: NSObject, WKScriptMessageHandler {
    static let handlerName = "VaaFileBridge"
    static let maxChunkBytes = 256 * 1024

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "VaaFileBridgeHandler"
    )

    private struct ActiveTransfer {
        let fileName: String
        let fileURL: URL
        let handle: FileHandle
        var receivedChunks: Int
        let totalChunks: Int?
    }

    private let portalState: ExternalPortalState
    private var transfers: [String: ActiveTransfer] = [:]

    init(portalState: ExternalPortalState) {
        self.portalState = portalState
    }

    static func bootstrapUserScript() -> WKUserScript {
        let source = """
        (() => {
            if (window.__vauFileBridgeInstalled) { return; }
            window.__vauFileBridgeInstalled = true;
            window.VaaFileBridge = {
                postMessage(payload) {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.VaaFileBridge) {
                        window.webkit.messageHandlers.VaaFileBridge.postMessage(payload);
                    }
                }
            };
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == Self.handlerName else { return }
        guard let payload = decodeMessageBody(message.body) else {
            Self.logger.warning("Ignored malformed VaaFileBridge payload")
            portalState.downloadState = .failed(message: "Invalid download payload")
            return
        }

        let action = (payload["action"] as? String ?? payload["type"] as? String ?? "").lowercased()
        let transferID = payload["transferId"] as? String ?? payload["id"] as? String ?? "default"

        switch action {
        case "start":
            beginTransfer(id: transferID, payload: payload)
        case "chunk":
            appendChunk(id: transferID, payload: payload)
        case "finish", "complete", "end":
            finishTransfer(id: transferID)
        case "abort", "cancel", "error":
            abortTransfer(
                id: transferID,
                message: payload["message"] as? String ?? "Download cancelled"
            )
        case "download":
            handleSingleShotDownload(payload: payload)
        default:
            if payload["data"] != nil || payload["base64"] != nil {
                handleSingleShotDownload(payload: payload)
            } else {
                Self.logger.debug("Unhandled VaaFileBridge action: \(action, privacy: .public)")
            }
        }
    }

    func cleanupActiveTransfers() {
        for (_, transfer) in transfers {
            try? transfer.handle.close()
            try? FileManager.default.removeItem(at: transfer.fileURL)
        }
        transfers.removeAll()
    }

    func presentShareSheet(for fileURL: URL) {
        guard let presenter = topViewController() else {
            Self.logger.warning("Could not locate presenter for file share sheet")
            return
        }

        let activityVC = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(activityVC, animated: true)
    }

    private func beginTransfer(id: String, payload: [String: Any]) {
        abortTransferSilently(id: id)

        let rawName = payload["fileName"] as? String ?? payload["filename"] as? String ?? "vau-download.bin"
        let fileName = sanitizedFileName(rawName)
        let totalChunks = payload["totalChunks"] as? Int

        do {
            let fileURL = try prepareTempFileURL(fileName: fileName)
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: fileURL)
            transfers[id] = ActiveTransfer(
                fileName: fileName,
                fileURL: fileURL,
                handle: handle,
                receivedChunks: 0,
                totalChunks: totalChunks
            )
            portalState.downloadState = .downloading(fileName: fileName, progress: 0.0)
        } catch {
            Self.logger.error("Failed to open temp file for VaaFileBridge: \(error.localizedDescription, privacy: .public)")
            portalState.downloadState = .failed(message: error.localizedDescription)
        }
    }

    private func appendChunk(id: String, payload: [String: Any]) {
        if transfers[id] == nil {
            beginTransfer(id: id, payload: payload)
        }
        guard var transfer = transfers[id] else { return }

        guard
            let rawChunk = payload["data"] as? String ?? payload["chunk"] as? String,
            let chunkData = decodeBase64(rawChunk)
        else {
            abortTransfer(id: id, message: "Corrupt base64 download chunk")
            return
        }

        do {
            try transfer.handle.write(contentsOf: chunkData)
            transfer.receivedChunks += 1
            transfers[id] = transfer

            let progress: Double?
            if let total = transfer.totalChunks, total > 0 {
                progress = min(1.0, Double(transfer.receivedChunks) / Double(total))
            } else {
                progress = nil
            }
            portalState.downloadState = .downloading(fileName: transfer.fileName, progress: progress)
        } catch {
            Self.logger.error("Failed to write VaaFileBridge chunk: \(error.localizedDescription, privacy: .public)")
            abortTransfer(id: id, message: error.localizedDescription)
        }
    }

    private func finishTransfer(id: String) {
        guard let transfer = transfers.removeValue(forKey: id) else { return }
        do {
            try transfer.handle.close()
            portalState.downloadState = .completed(fileName: transfer.fileName)
            presentShareSheet(for: transfer.fileURL)
        } catch {
            Self.logger.error("Failed to finalize VaaFileBridge file: \(error.localizedDescription, privacy: .public)")
            try? FileManager.default.removeItem(at: transfer.fileURL)
            portalState.downloadState = .failed(message: error.localizedDescription)
        }
    }

    private func handleSingleShotDownload(payload: [String: Any]) {
        let rawName = payload["fileName"] as? String ?? payload["filename"] as? String ?? "vau-document.pdf"
        let fileName = sanitizedFileName(rawName)
        guard
            let encoded = payload["base64"] as? String ?? payload["data"] as? String,
            let bytes = decodeBase64(encoded)
        else {
            portalState.downloadState = .failed(message: "Invalid download data")
            return
        }

        portalState.downloadState = .downloading(fileName: fileName, progress: 0.5)
        do {
            let fileURL = try prepareTempFileURL(fileName: fileName)
            try bytes.write(to: fileURL, options: .atomic)
            portalState.downloadState = .completed(fileName: fileName)
            presentShareSheet(for: fileURL)
        } catch {
            Self.logger.error("Single-shot VaaFileBridge write failed: \(error.localizedDescription, privacy: .public)")
            portalState.downloadState = .failed(message: error.localizedDescription)
        }
    }

    private func abortTransfer(id: String, message: String) {
        abortTransferSilently(id: id)
        portalState.downloadState = .failed(message: message)
    }

    private func abortTransferSilently(id: String) {
        guard let existing = transfers.removeValue(forKey: id) else { return }
        try? existing.handle.close()
        try? FileManager.default.removeItem(at: existing.fileURL)
    }

    private func decodeMessageBody(_ body: Any) -> [String: Any]? {
        if let dict = body as? [String: Any] {
            return dict
        }
        if let jsonString = body as? String,
           let data = jsonString.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            return dict
        }
        return nil
    }

    private func decodeBase64(_ raw: String) -> Data? {
        let stripped: String
        if let commaIndex = raw.firstIndex(of: ","), raw[..<commaIndex].contains("base64") {
            stripped = String(raw[raw.index(after: commaIndex)...])
        } else {
            stripped = raw
        }
        return Data(base64Encoded: stripped, options: .ignoreUnknownCharacters)
    }

    private func sanitizedFileName(_ raw: String) -> String {
        let base = URL(fileURLWithPath: raw).lastPathComponent
        let cleaned = base
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "vau-file.bin" : cleaned
    }

    private func prepareTempFileURL(fileName: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("VAUFileBridge", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let uniqueName = "\(UUID().uuidString.prefix(8))-\(fileName)"
        return directory.appendingPathComponent(uniqueName, isDirectory: false)
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: \.isKeyWindow)?
            .rootViewController
            ?? scenes.first?.windows.first?.rootViewController

        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}

@MainActor
final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    private weak var target: (any WKScriptMessageHandler)?

    init(target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
