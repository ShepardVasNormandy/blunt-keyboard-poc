// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BluntCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "BluntCore", targets: ["BluntCore"])],
    targets: [
        .target(name: "BluntCore", resources: [.process("Resources")]),
        .executableTarget(name: "bench", dependencies: ["BluntCore"]),
        .testTarget(name: "BluntCoreTests", dependencies: ["BluntCore"], resources: [.copy("Fixtures")]),
    ]
)
