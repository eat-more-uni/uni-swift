// swift-tools-version: 6.0
import PackageDescription

// Offline harness: the script copies the actual app model and its Xcode tests here.
let package = Package(
    name: "EmailSignInHarness",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "EmailSignInHarness"),
        .testTarget(name: "EmailSignInHarnessTests", dependencies: ["EmailSignInHarness"])
    ]
)
