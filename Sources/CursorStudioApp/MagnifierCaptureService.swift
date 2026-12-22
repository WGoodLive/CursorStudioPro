import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

@MainActor
final class MagnifierCaptureService {
    private var isCapturing = false
    private(set) var latestImage: CGImage?

    var hasScreenCapturePermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    func captureAround(appKitScreenPoint: CGPoint, sourceDiameterPoints: CGFloat, onCaptured: @escaping @MainActor (CGImage) -> Void) {
        guard !isCapturing, hasScreenCapturePermission else { return }
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return }

        // Convert AppKit bottom-left global coordinates to Quartz top-left global coordinates
        let quartzX = appKitScreenPoint.x
        let quartzY = primaryHeight - appKitScreenPoint.y
        let half = max(16.0, sourceDiameterPoints * 0.5)
        let captureRect = CGRect(
            x: quartzX - half,
            y: quartzY - half,
            width: half * 2.0,
            height: half * 2.0
        )

        isCapturing = true
        Task {
            defer { Task { @MainActor in self.isCapturing = false } }
            if #available(macOS 15.2, *),
               let image = try? await SCScreenshotManager.captureImage(in: captureRect) {
                await MainActor.run {
                    self.latestImage = image
                    onCaptured(image)
                }
            }
        }
    }

    func clear() {
        latestImage = nil
    }
}
