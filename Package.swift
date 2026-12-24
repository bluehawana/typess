// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Typess",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [
        .library(name: "TypessCore", targets: ["TypessCore"])
    ],
    targets: [
        // Shared by the Mac app and the iOS app: the proofreading prompts and result checks.
        .target(name: "TypessCore", path: "Sources/TypessCore"),
        // The Mac menu bar app.
        .executableTarget(name: "Typess", dependencies: ["TypessCore"], path: "Sources/Typess"),
        .testTarget(name: "TypessCoreTests", dependencies: ["TypessCore"]),
        .testTarget(name: "TypessTests", dependencies: ["Typess"]),
    ]
)
