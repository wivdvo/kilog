// swift-tools-version: 6.0
import PackageDescription

// Only for the tests: `swift test`. The server itself needs an iCloud entitlement,
// so kilogMCP.xcodeproj builds it, from the same files.
let package = Package(
    name: "kilogMCP",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "KilogMCPCore", path: "Sources/Core"),
        .testTarget(name: "KilogMCPCoreTests", dependencies: ["KilogMCPCore"], path: "Tests")
    ],
    swiftLanguageModes: [.v5]
)
