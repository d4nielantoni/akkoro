// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Akkoro",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Akkoro", path: "Sources/Akkoro")]
)
