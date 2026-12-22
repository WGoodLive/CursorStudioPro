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
    func resetSystemCoreCursors() -> Bool
}

public final class SkyLightCursorBridge: CursorSystemBridge, @unchecked Sendable {
    public static let coreGraphicsDefaultIdentifiers: [String] = [
        "com.apple.coregraphics.Arrow",
        "com.apple.coregraphics.IBeam",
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
    private typealias CoreCursorUnregisterAllFn = @convention(c) (Int32) -> Int32
    private typealias CoreCursorSetFn = @convention(c) (Int32, Int32) -> Int32

    private let mainConnectionID: MainConnectionIDFn?
    private let copyRegisteredImages: CopyRegisteredCursorImagesFn?
    private let registerWithImages: RegisterCursorWithImagesFn?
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

        var pngFrames: [Data] = []
        pngFrames.reserveCapacity(count)

        for idx in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(cfArray, idx) else { continue }
            let cgImage = unsafeBitCast(rawPtr, to: CGImage.self)
            if let png = Self.encodeCGImageToPNG(cgImage) {
                pngFrames.append(png)
            }
        }

        guard !pngFrames.isEmpty else { return nil }

        return CapeCursorDefinition(
            frameCount: pngFrames.count,
            frameDuration: Double(frameDuration),
            hotSpotX: Double(hotSpot.x),
            hotSpotY: Double(hotSpot.y),
            pointsWide: Double(size.width),
            pointsHigh: Double(size.height),
            representations: pngFrames
        )
    }

    public func registerCursor(identifier: String, definition: CapeCursorDefinition) -> Bool {
        if registerExact(identifier: identifier, definition: definition) {
            return true
        }
        if definition.representations.count > 24 {
            let resampled = CapeThemeCodec.resampleFramesIfNeeded(definition, maxFrames: 24)
            return registerExact(identifier: identifier, definition: resampled)
        }
        return false
    }

    private func registerExact(identifier: String, definition: CapeCursorDefinition) -> Bool {
        guard let mainConnectionID, let registerWithImages else { return false }
        let cid = mainConnectionID()
        guard cid != 0 else { return false }

        var cgImages: [CGImage] = []
        cgImages.reserveCapacity(definition.representations.count)

        for data in definition.representations {
            if let img = Self.decodePNGToSRGBCGImage(data) {
                cgImages.append(img)
            }
        }
        guard !cgImages.isEmpty else { return false }

        let width = max(1.0, definition.pointsWide)
        let height = max(1.0, definition.pointsHigh)
        let hotX = min(max(0.0, definition.hotSpotX), width - 0.01)
        let hotY = min(max(0.0, definition.hotSpotY), height - 0.01)

        var seed: Int32 = 0
        let err = identifier.withCString { cName in
            registerWithImages(
                cid,
                cName,
                true,
                true,
                CGSize(width: width, height: height),
                CGPoint(x: hotX, y: hotY),
                UInt(cgImages.count),
                CGFloat(max(0.0, definition.frameDuration)),
                cgImages as CFArray,
                &seed
            )
        }
        return err == 0
    }

    public func resetSystemCoreCursors() -> Bool {
        guard let mainConnectionID,
              let coreCursorUnregisterAll,
              let coreCursorSet else {
            return false
        }
        let cid = mainConnectionID()
        guard cid != 0 else { return false }

        let err = coreCursorUnregisterAll(cid)
        for cursorID: Int32 in 0..<45 {
            _ = coreCursorSet(cid, cursorID)
        }
        _ = coreCursorSet(cid, 0)
        return err == 0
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
