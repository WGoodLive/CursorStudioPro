import Foundation

public struct CapeCursorDefinition: Codable, Equatable, Sendable {
    public var frameCount: Int
    public var frameDuration: Double
    public var hotSpotX: Double
    public var hotSpotY: Double
    public var pointsWide: Double
    public var pointsHigh: Double
    public var representations: [Data]

    public init(
        frameCount: Int,
        frameDuration: Double,
        hotSpotX: Double,
        hotSpotY: Double,
        pointsWide: Double,
        pointsHigh: Double,
        representations: [Data]
    ) {
        self.frameCount = frameCount
        self.frameDuration = frameDuration
        self.hotSpotX = hotSpotX
        self.hotSpotY = hotSpotY
        self.pointsWide = pointsWide
        self.pointsHigh = pointsHigh
        self.representations = representations
    }
}

public struct CapeTheme: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var author: String
    public var version: Double
    public var hiDPI: Bool
    public var cursors: [String: CapeCursorDefinition]

    public init(
        id: String,
        name: String,
        author: String,
        version: Double = 2.0,
        hiDPI: Bool = true,
        cursors: [String: CapeCursorDefinition]
    ) {
        self.id = id
        self.name = name
        self.author = author
        self.version = version
        self.hiDPI = hiDPI
        self.cursors = cursors
    }

    public func definition(for role: CursorRole) -> CapeCursorDefinition? {
        for identifier in role.macOSIdentifiers {
            if let def = cursors[identifier] {
                return def
            }
        }
        return nil
    }
}
