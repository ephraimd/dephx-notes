// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DephxKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "DephxKit", targets: ["DephxKit"])
    ],
    targets: [
        .target(name: "DephxKit", resources: [.process("Resources")]),
        .testTarget(name: "DephxKitTests", dependencies: ["DephxKit"])
    ],
    swiftLanguageModes: [.v5]
)
