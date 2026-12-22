import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

@MainActor
final class MagnifierCaptureService {
    private var isCapturing = false
    private var captureGeneration: UInt64 = 0
    private(set) var latestImage: CGImage?

    var hasScreenCapturePermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    func captureAround(
        appKitScreenPoint: CGPoint,
        sourceDiameterPoints: CGFloat,
        onCaptured: @escaping @MainActor (CGImage) -> Void
    ) {
        guard !isCapturing, hasScreenCapturePermission else { return }
        let primaryScreen = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first
        guard let primaryHeight = primaryScreen?.frame.height else { return }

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

        let expectedGeneration = captureGeneration
        isCapturing = true
        Task { @MainActor in
            defer { self.isCapturing = false }
            if let image = try? await SCScreenshotManager.captureImage(in: captureRect),
               self.captureGeneration == expectedGeneration {
                self.latestImage = image
                onCaptured(image)
            }
        }
    }

    func clear() {
        captureGeneration &+= 1
        latestImage = nil
    }
}
