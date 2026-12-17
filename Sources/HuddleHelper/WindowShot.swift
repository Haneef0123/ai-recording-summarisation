import AppKit
import ScreenCaptureKit

/// One screenshot of the window you are looking at (the topmost normal window that is not ours), as a PNG.
/// Nothing is drawn on screen and nothing is written to disk.
enum WindowShot {
    enum Failure: LocalizedError {
        case permission, noWindow
        var errorDescription: String? {
            switch self {
            case .permission:
                "Screen Recording is off for Huddle Helper. Allow it in System Settings > Privacy & Security > Screen & System Audio Recording, then try again."
            case .noWindow: "No other window to read. Bring the window with the question to the front, then try again."
            }
        }
    }

    /// The id of the first window in a front-to-back window list that is a normal window of another app and
    /// big enough to hold a question.
    static func frontWindowID(in list: [[String: Any]], excluding pid: Int32) -> CGWindowID? {
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != pid,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  bounds.width >= 300, bounds.height >= 200,
                  let id = w[kCGWindowNumber as String] as? Int else { continue }
            return CGWindowID(id)
        }
        return nil
    }

    static func capture() async throws -> Data {
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()  // shows the system prompt once; the user answers it
            throw Failure.permission
        }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        guard let id = frontWindowID(in: list ?? [], excluding: ProcessInfo.processInfo.processIdentifier) else { throw Failure.noWindow }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw Failure.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scale = Double(filter.pointPixelScale)
        let (w, h) = (window.frame.width * scale, window.frame.height * scale)
        let shrink = min(1, 1600 / max(w, h))  // the longest side is at most 1600 px; text stays readable
        config.width = Int(w * shrink)
        config.height = Int(h * shrink)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.noWindow }
        return png
    }
}
