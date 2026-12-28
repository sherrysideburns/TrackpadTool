// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TrackpadTool",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "TrackpadTool",
            path: "Sources/TrackpadTool"
        ),
        .testTarget(
            name: "TrackpadToolTests",
            dependencies: ["TrackpadTool"],
            path: "Tests/TrackpadToolTests",
            // The Command Line Tools don't tell the compiler where the
            // Swift Testing macros are.
            swiftSettings: [.unsafeFlags(["-plugin-path", "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"])]
        )
    ]
)
