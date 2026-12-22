// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CursorStudioPro",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "CursorStudioCore", targets: ["CursorStudioCore"])
    ],
    targets: [
        .target(
            name: "CursorStudioCore",
            path: "Sources/CursorStudioCore"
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
