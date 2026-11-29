// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HuddleHelper",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(name: "HuddleHelper"),
        .testTarget(name: "HuddleHelperTests", dependencies: ["HuddleHelper"]),
    ]
)
