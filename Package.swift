// swift-tools-version:5.9
// The money math, tax rules and receipt reading: no UI, unit tested by `swift test` in CI.
import PackageDescription

let package = Package(
    name: "StubCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "StubCore", path: "StubCore"),
        .testTarget(name: "StubCoreTests", dependencies: ["StubCore"], path: "Tests/StubCoreTests"),
    ]
)
