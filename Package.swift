// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CursorStudioPro",
    platforms: [
        .macOS("15.2")
    ],
    products: [
        .library(name: "CursorStudioCore", targets: ["CursorStudioCore"]),
        .executable(name: "CursorStudioApp", targets: ["CursorStudioApp"]),
        .executable(name: "ThemePackagerCLI", targets: ["ThemePackagerCLI"])
    ],
    targets: [
        .target(
            name: "CursorStudioCore",
            path: "Sources/CursorStudioCore"
        ),
        .executableTarget(
            name: "CursorStudioApp",
            dependencies: ["CursorStudioCore"],
            path: "Sources/CursorStudioApp"
        ),
        .executableTarget(
            name: "ThemePackagerCLI",
            dependencies: ["CursorStudioCore"],
            path: "Sources/ThemePackagerCLI"
        ),
        .testTarget(
            name: "CursorStudioCoreTests",
            dependencies: ["CursorStudioCore"],
            path: "Tests/CursorStudioCoreTests",
            swiftSettings: [
                .unsafeFlags([
                    "-plugin-path",
                    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
                ])
            ]
        )
    ]
)
