import AppKit
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

public protocol CursorSystemBridge: Sendable {
    var isAvailable: Bool { get }
    func copyRegisteredCursor(identifier: String) -> CapeCursorDefinition?
    func registerCursor(identifier: String, definition: CapeCursorDefinition) -> Bool
    func unregisterCoreCursors() -> Bool
    func resetSystemCoreCursors() -> Bool
}

public extension CursorSystemBridge {
    func unregisterCoreCursors() -> Bool {
        resetSystemCoreCursors()
    }
}

public final class SkyLightCursorBridge: CursorSystemBridge, @unchecked Sendable {
    public static let coreGraphicsDefaultIdentifiers: [String] = [
        "com.apple.coregraphics.Arrow",
        "com.apple.coregraphics.ArrowS",
        "com.apple.coregraphics.IBeam",
        "com.apple.coregraphics.IBeamS",
        "com.apple.coregraphics.IBeamXOR",
        "com.apple.coregraphics.Alias",
        "com.apple.coregraphics.Copy",
        "com.apple.coregraphics.Move",
        "com.apple.coregraphics.ArrowCtx",
        "com.apple.coregraphics.Wait",
        "com.apple.coregraphics.Empty"
    ]

    private typealias MainConnectionIDFn = @convention(c) () -> Int32
    private typealias CopyRegisteredCursorImagesFn = @convention(c) (
        Int32,
        UnsafePointer<CChar>,
        UnsafeMutablePointer<CGSize>,
        UnsafeMutablePointer<CGPoint>,
        UnsafeMutablePointer<UInt>,
        UnsafeMutablePointer<CGFloat>,
        UnsafeMutablePointer<Unmanaged<CFArray>?>
    ) -> Int32
    private typealias RegisterCursorWithImagesFn = @convention(c) (
        Int32,
        UnsafePointer<CChar>,
        Bool,
        Bool,
        CGSize,
        CGPoint,
        UInt,
        CGFloat,
        CFArray,
        UnsafeMutablePointer<Int32>
    ) -> Int32
    private typealias SetDockCursorOverrideFn = @convention(c) (Int32, Bool) -> Void
    private typealias CoreCursorUnregisterAllFn = @convention(c) (Int32) -> Int32
    private typealias CoreCursorSetFn = @convention(c) (Int32, Int32) -> Int32

    private let mainConnectionID: MainConnectionIDFn?
    private let copyRegisteredImages: CopyRegisteredCursorImagesFn?
    private let registerWithImages: RegisterCursorWithImagesFn?
    private let setDockCursorOverride: SetDockCursorOverrideFn?
    private let coreCursorUnregisterAll: CoreCursorUnregisterAllFn?
    private let coreCursorSet: CoreCursorSetFn?

    public init() {
        let skyLight = dlopen(
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
            RTLD_LAZY | RTLD_GLOBAL
        )
        let hiServices = dlopen(
            "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework/Versions/A/HIServices",
            RTLD_LAZY | RTLD_GLOBAL
        )

        if let skyLight, let sym = dlsym(skyLight, "CGSMainConnectionID") {
            mainConnectionID = unsafeBitCast(sym, to: MainConnectionIDFn.self)
        } else {
            mainConnectionID = nil
        }

        if let skyLight, let sym = dlsym(skyLight, "CGSCopyRegisteredCursorImages") {
            copyRegisteredImages = unsafeBitCast(sym, to: CopyRegisteredCursorImagesFn.self)
        } else {
            copyRegisteredImages = nil
        }

        if let skyLight, let sym = dlsym(skyLight, "CGSRegisterCursorWithImages") {
            registerWithImages = unsafeBitCast(sym, to: RegisterCursorWithImagesFn.self)
        } else {
            registerWithImages = nil
        }

        if let skyLight, let sym = dlsym(skyLight, "CGSSetDockCursorOverride") {
            setDockCursorOverride = unsafeBitCast(sym, to: SetDockCursorOverrideFn.self)
        } else {
            setDockCursorOverride = nil
        }

        if let hiServices, let sym = dlsym(hiServices, "CoreCursorUnregisterAll") {
            coreCursorUnregisterAll = unsafeBitCast(sym, to: CoreCursorUnregisterAllFn.self)
        } else {
            coreCursorUnregisterAll = nil
        }

        if let hiServices, let sym = dlsym(hiServices, "CoreCursorSet") {
            coreCursorSet = unsafeBitCast(sym, to: CoreCursorSetFn.self)
        } else {
            coreCursorSet = nil
        }
    }

    public var isAvailable: Bool {
        mainConnectionID != nil && copyRegisteredImages != nil && registerWithImages != nil
    }

    public func copyRegisteredCursor(identifier: String) -> CapeCursorDefinition? {
        guard let mainConnectionID, let copyRegisteredImages else { return nil }
        let cid = mainConnectionID()
        guard cid != 0 else { return nil }

        var size = CGSize.zero
        var hotSpot = CGPoint.zero
        var frameCount: UInt = 0
        var frameDuration: CGFloat = 0
        var unmanagedArray: Unmanaged<CFArray>?

        let err = identifier.withCString { cName in
            copyRegisteredImages(cid, cName, &size, &hotSpot, &frameCount, &frameDuration, &unmanagedArray)
        }
        guard err == 0, let cfArray = unmanagedArray?.takeRetainedValue() else {
            return nil
        }

        let count = CFArrayGetCount(cfArray)
        guard count > 0 else { return nil }

        var pngReps: [Data] = []
        pngReps.reserveCapacity(count)

        for idx in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(cfArray, idx) else { continue }
            let cgImage = unsafeBitCast(rawPtr, to: CGImage.self)
            if let png = Self.encodeCGImageToPNG(cgImage) {
                pngReps.append(png)
            }
        }

        guard !pngReps.isEmpty else { return nil }

        let declaredFrames = max(1, Int(frameCount))
        let rawCapeDict: [String: Any] = [
            "CapeName": "SystemReadback",
            "Identifier": "com.cursorstudio.readback",
            "Cursors": [
                identifier: [
                    "FrameCount": declaredFrames,
                    "FrameDuration": Double(frameDuration),
                    "HotSpotX": Double(hotSpot.x),
                    "HotSpotY": Double(hotSpot.y),
                    "PointsWide": Double(size.width),
                    "PointsHigh": Double(size.height),
                    "Representations": pngReps
                ]
            ]
        ]
        if let plist = try? PropertyListSerialization.data(fromPropertyList: rawCapeDict, format: .binary, options: 0),
           let normalized = try? CapeThemeCodec.decode(plistData: plist),
           let def = normalized.cursors[identifier] {
            return def
        }

        return CapeCursorDefinition(
            frameCount: declaredFrames,
            frameDuration: Double(frameDuration),
            hotSpotX: Double(hotSpot.x),
            hotSpotY: Double(hotSpot.y),
            pointsWide: Double(size.width),
            pointsHigh: Double(size.height),
            representations: pngReps
        )
    }

    public func registerCursor(identifier: String, definition: CapeCursorDefinition) -> Bool {
        let safeDef = definition.representations.count > 24
            ? CapeThemeCodec.resampleFramesIfNeeded(definition, maxFrames: 24)
            : definition
        return registerExact(identifier: identifier, definition: safeDef)
    }

    private func registerExact(identifier: String, definition: CapeCursorDefinition) -> Bool {
        guard let mainConnectionID, let registerWithImages else { return false }
        let cid = mainConnectionID()
        guard cid != 0 else { return false }

        var frameImages: [CGImage] = []
        frameImages.reserveCapacity(definition.representations.count)

        for data in definition.representations {
            if let img = Self.decodePNGToSRGBCGImage(data) {
                frameImages.append(img)
            }
        }
        guard !frameImages.isEmpty else { return false }

        let ptsW = max(1.0, round(definition.pointsWide))
        let ptsH = max(1.0, round(definition.pointsHigh))
        let hotX = min(max(0.0, definition.hotSpotX), ptsW - 0.01)
        let hotY = min(max(0.0, definition.hotSpotY), ptsH - 0.01)
        let actualFrameCount = frameImages.count

        // WindowServer expects CFArray of multi-DPI vertical sprite sheets ([1xSheet, 2xSheet]),
        // where each sheet stacks `actualFrameCount` frames top-to-bottom.
        var densitySheets: [CGImage] = []
        for densityScale in [1, 2] {
            if let sheet = Self.buildVerticalSpriteSheet(
                frames: frameImages,
                framePixelWidth: max(1, Int(ptsW) * densityScale),
                framePixelHeight: max(1, Int(ptsH) * densityScale)
            ) {
                densitySheets.append(sheet)
            }
        }
        guard !densitySheets.isEmpty else { return false }

        var seed: Int32 = 0
        let err = identifier.withCString { cName in
            registerWithImages(
                cid,
                cName,
                true,
                true,
                CGSize(width: ptsW, height: ptsH),
                CGPoint(x: hotX, y: hotY),
                UInt(actualFrameCount),
                CGFloat(actualFrameCount > 1 ? max(0.016, definition.frameDuration) : 0.0),
                densitySheets as CFArray,
                &seed
            )
        }

        if err == 0 && (
            identifier == "com.apple.coregraphics.Arrow"
            || identifier == "com.apple.coregraphics.ArrowS"
            || identifier == "com.apple.coregraphics.IBeam"
            || identifier == "com.apple.coregraphics.IBeamS"
        ) {
            setDockCursorOverride?(cid, false)
        }
        return err == 0
    }

    /// Unlocks system core cursors before applying a custom theme without re-seeding native Arrow/IBeam locks.
    public func unregisterCoreCursors() -> Bool {
        guard let mainConnectionID, let coreCursorUnregisterAll else { return false }
        let cid = mainConnectionID()
        guard cid != 0 else { return false }
        return coreCursorUnregisterAll(cid) == 0
    }

    /// Unregisters custom overrides AND re-seeds all native HIServices + SIP-backed default Arrow/IBeam cursors.
    public func resetSystemCoreCursors() -> Bool {
        guard let mainConnectionID,
              let coreCursorUnregisterAll,
              let coreCursorSet else {
            return false
        }
        let cid = mainConnectionID()
        guard cid != 0 else { return false }

        let err = coreCursorUnregisterAll(cid)
        restoreImmutableSystemPointerAndIBeam(cid: cid)
        for cursorID: Int32 in 2..<45 {
            _ = coreCursorSet(cid, cursorID)
        }
        _ = coreCursorSet(cid, 0)
        return err == 0
    }

    private func restoreImmutableSystemPointerAndIBeam(cid: Int32) {
        guard let registerWithImages else { return }
        let baseDirs = [
            "/System/Library/PrivateFrameworks/AccessibilitySupport.framework/Versions/A/Frameworks/AccessibilityFoundation.framework/Versions/A/Resources/Cursors-macOS16",
            "/System/Library/PrivateFrameworks/AccessibilitySupport.framework/Versions/A/Frameworks/AccessibilityFoundation.framework/Versions/A/Resources/Cursors"
        ]
        let fm = FileManager.default
        guard let dir = baseDirs.first(where: { fm.fileExists(atPath: "\($0)/default-pointer-0.png") }) else {
            return
        }

        let pointerReps: [CGImage] = [1, 2].compactMap { scale in
            let url = URL(fileURLWithPath: "\(dir)/default-pointer-\(scale - 1).png")
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                return nil
            }
            return Self.buildVerticalSpriteSheet(frames: [raw], framePixelWidth: 28 * scale, framePixelHeight: 40 * scale)
        }
        if !pointerReps.isEmpty {
            for ident in ["com.apple.coregraphics.Arrow", "com.apple.coregraphics.ArrowS", "com.apple.cursor.0"] {
                var seed: Int32 = 0
                _ = ident.withCString { cName in
                    registerWithImages(
                        cid,
                        cName,
                        true,
                        true,
                        CGSize(width: 28.0, height: 40.0),
                        CGPoint(x: 5.0, y: 5.0),
                        1,
                        0.0,
                        pointerReps as CFArray,
                        &seed
                    )
                }
            }
        }

        let ibeamReps: [CGImage] = [1, 2].compactMap { scale in
            let idx = scale - 1
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: "\(dir)/default-iBeam-\(idx).png")),
                  let raw = Self.decodePNGToSRGBCGImage(data) else {
                return nil
            }
            return Self.buildVerticalSpriteSheet(frames: [raw], framePixelWidth: 23 * scale, framePixelHeight: 22 * scale)
        }
        if !ibeamReps.isEmpty {
            for ident in ["com.apple.coregraphics.IBeam", "com.apple.coregraphics.IBeamS", "com.apple.cursor.1"] {
                var seed: Int32 = 0
                _ = ident.withCString { cName in
                    registerWithImages(
                        cid,
                        cName,
                        true,
                        true,
                        CGSize(width: 23.0, height: 22.0),
                        CGPoint(x: 12.0, y: 11.0),
                        1,
                        0.0,
                        ibeamReps as CFArray,
                        &seed
                    )
                }
            }
        }
    }

    private static func buildVerticalSpriteSheet(
        frames: [CGImage],
        framePixelWidth: Int,
        framePixelHeight: Int
    ) -> CGImage? {
        let count = frames.count
        guard count >= 1,
              framePixelWidth >= 1,
              framePixelHeight >= 1,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }

        let totalHeight = framePixelHeight * count
        guard let ctx = CGContext(
            data: nil,
            width: framePixelWidth,
            height: totalHeight,
            bitsPerComponent: 8,
            bytesPerRow: framePixelWidth * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.clear(CGRect(x: 0, y: 0, width: framePixelWidth, height: totalHeight))
        ctx.interpolationQuality = .high

        // Top-to-bottom frame order: frame 0 sits at the top of the CGImage (`y = totalHeight - framePixelHeight`)
        for (index, frame) in frames.enumerated() {
            let destY = totalHeight - (index + 1) * framePixelHeight
            ctx.draw(
                frame,
                in: CGRect(x: 0, y: destY, width: framePixelWidth, height: framePixelHeight)
            )
        }

        return ctx.makeImage()
    }

    private static func encodeCGImageToPNG(_ image: CGImage) -> Data? {
        guard let mutableData = CFDataCreateMutable(kCFAllocatorDefault, 0),
              let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }

    private static func decodePNGToSRGBCGImage(_ data: Data) -> CGImage? {
        if let rep = NSBitmapImageRep(data: data) {
            let retagged = rep.retagging(with: .sRGB) ?? rep
            if let cg = retagged.cgImage {
                return cg
            }
        }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}
