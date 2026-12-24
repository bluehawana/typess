// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Typess",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Typess", path: "Sources/Typess")
    ]
)
