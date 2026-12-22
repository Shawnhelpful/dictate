// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Dictate",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Dictate", path: "Sources/Dictate")]
)
