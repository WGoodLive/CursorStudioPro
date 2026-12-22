import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct XcursorFrame: Sendable, Equatable {
    public let nominalSize: UInt32
    public let width: Int
    public let height: Int
    public let hotSpotX: Int
    public let hotSpotY: Int
    public let delayMs: UInt32
    public let pngData: Data

    public init(
        nominalSize: UInt32,
        width: Int,
        height: Int,
        hotSpotX: Int,
        hotSpotY: Int,
        delayMs: UInt32,
        pngData: Data
    ) {
        self.nominalSize = nominalSize
        self.width = width
        self.height = height
        self.hotSpotX = hotSpotX
        self.hotSpotY = hotSpotY
        self.delayMs = delayMs
        self.pngData = pngData
    }
}

public struct ParsedXcursor: Sendable, Equatable {
    public let frames: [XcursorFrame]
    public let nominalSize: UInt32

    public init(frames: [XcursorFrame], nominalSize: UInt32) {
        self.frames = frames
        self.nominalSize = nominalSize
    }
}

public enum XcursorParseError: Error, Equatable, Sendable {
    case invalidMagic
    case truncatedHeader
    case truncatedTOC
    case truncatedChunk
    case noImageChunks
    case invalidDimensions
    case imageEncodingFailed
}

/// Pure-Swift binary parser for X11 / Freedesktop `Xcursor` files (`"Xcur"` magic `0x72756358`).
public enum XcursorParser {
    private static let magic: UInt32 = 0x7275_6358 // "Xcur"
    private static let imageChunkType: UInt32 = 0xFFFD_0002
    private static let maxTOCEntries: UInt32 = 4096
    private static let maxDimension: UInt32 = 512

    public static func parse(data: Data, preferredSize: UInt32 = 64) throws -> ParsedXcursor {
        guard data.count >= 16 else {
            throw XcursorParseError.truncatedHeader
        }

        let fileMagic = try readUInt32LE(from: data, at: 0, error: .truncatedHeader)
        guard fileMagic == magic else {
            throw XcursorParseError.invalidMagic
        }

        let headerBytes = try readUInt32LE(from: data, at: 4, error: .truncatedHeader)
        guard headerBytes >= 16, Int(headerBytes) <= data.count else {
            throw XcursorParseError.truncatedHeader
        }

        let ntoc = try readUInt32LE(from: data, at: 12, error: .truncatedHeader)
        guard ntoc <= maxTOCEntries else {
            throw XcursorParseError.truncatedTOC
        }

        let tocByteLength = Int(ntoc) * 12
        let tocStart = Int(headerBytes)
        guard tocStart + tocByteLength <= data.count else {
            throw XcursorParseError.truncatedTOC
        }

        struct TOCEntry {
            let subtype: UInt32
            let position: Int
        }

        var imageEntries: [TOCEntry] = []
        imageEntries.reserveCapacity(Int(ntoc))

        for index in 0..<Int(ntoc) {
            let entryOffset = tocStart + index * 12
            let chunkType = try readUInt32LE(from: data, at: entryOffset, error: .truncatedTOC)
            let subtype = try readUInt32LE(from: data, at: entryOffset + 4, error: .truncatedTOC)
            let position = try readUInt32LE(from: data, at: entryOffset + 8, error: .truncatedTOC)
            if chunkType == imageChunkType {
                imageEntries.append(TOCEntry(subtype: subtype, position: Int(position)))
            }
        }

        guard !imageEntries.isEmpty else {
            throw XcursorParseError.noImageChunks
        }

        let availableSizes = Set(imageEntries.map(\.subtype))
        let chosenSize: UInt32
        if availableSizes.contains(preferredSize) {
            chosenSize = preferredSize
        } else if let nextLarger = availableSizes.filter({ $0 >= preferredSize }).min() {
            chosenSize = nextLarger
        } else if let largest = availableSizes.max() {
            chosenSize = largest
        } else {
            throw XcursorParseError.noImageChunks
        }

        let matchingEntries = imageEntries.filter { $0.subtype == chosenSize }
        var frames: [XcursorFrame] = []
        frames.reserveCapacity(matchingEntries.count)
        var chunkCache: [Int: XcursorFrame] = [:]

        for entry in matchingEntries {
            let pos = entry.position
            if let cached = chunkCache[pos] {
                frames.append(cached)
                continue
            }
            guard pos >= 0, pos + 36 <= data.count else {
                throw XcursorParseError.truncatedChunk
            }

            let chunkHeaderSize = try readUInt32LE(from: data, at: pos, error: .truncatedChunk)
            let chunkType = try readUInt32LE(from: data, at: pos + 4, error: .truncatedChunk)
            guard chunkType == imageChunkType, chunkHeaderSize >= 36 else {
                throw XcursorParseError.truncatedChunk
            }

            let width = try readUInt32LE(from: data, at: pos + 16, error: .truncatedChunk)
            let height = try readUInt32LE(from: data, at: pos + 20, error: .truncatedChunk)
            let xhot = try readUInt32LE(from: data, at: pos + 24, error: .truncatedChunk)
            let yhot = try readUInt32LE(from: data, at: pos + 28, error: .truncatedChunk)
            let delay = try readUInt32LE(from: data, at: pos + 32, error: .truncatedChunk)

            guard width >= 1, height >= 1, width <= maxDimension, height <= maxDimension else {
                throw XcursorParseError.invalidDimensions
            }

            let pixelBytesStart = pos + Int(chunkHeaderSize)
            let pixelByteCount = Int(width) * Int(height) * 4
            guard pixelBytesStart >= 0, pixelBytesStart + pixelByteCount <= data.count else {
                throw XcursorParseError.truncatedChunk
            }

            let rawPixels = data.subdata(in: pixelBytesStart..<(pixelBytesStart + pixelByteCount))
            let pngData = try encodePremultipliedARGB32ToPNG(
                pixels: rawPixels,
                width: Int(width),
                height: Int(height)
            )

            let clampedHotX = min(max(Int(xhot), 0), Int(width) - 1)
            let clampedHotY = min(max(Int(yhot), 0), Int(height) - 1)

            let frame = XcursorFrame(
                nominalSize: chosenSize,
                width: Int(width),
                height: Int(height),
                hotSpotX: clampedHotX,
                hotSpotY: clampedHotY,
                delayMs: delay,
                pngData: pngData
            )
            chunkCache[pos] = frame
            frames.append(frame)
        }

        return ParsedXcursor(frames: frames, nominalSize: chosenSize)
    }

    private static func readUInt32LE(
        from data: Data,
        at offset: Int,
        error: XcursorParseError
    ) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else {
            throw error
        }
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1]) << 8
        let b2 = UInt32(data[data.startIndex + offset + 2]) << 16
        let b3 = UInt32(data[data.startIndex + offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    private static func encodePremultipliedARGB32ToPNG(
        pixels: Data,
        width: Int,
        height: Int
    ) throws -> Data {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: pixels as CFData) else {
            throw XcursorParseError.imageEncodingFailed
        }

        // Xcursor stores CARD32 words in little-endian 0xAARRGGBB (premultiplied alpha).
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            throw XcursorParseError.imageEncodingFailed
        }

        guard let mutableData = CFDataCreateMutable(kCFAllocatorDefault, 0),
              let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw XcursorParseError.imageEncodingFailed
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw XcursorParseError.imageEncodingFailed
        }
        return mutableData as Data
    }
}
