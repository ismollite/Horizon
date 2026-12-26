// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Horizon",
    defaultLocalization: "fr",
    platforms: [.iOS(.v17)],
    products: [.library(name: "Horizon", targets: ["Horizon"])],
    targets: [
        .target(name: "CPython"),
        .target(name: "Horizon", dependencies: ["CPython"]),
    ],
    swiftLanguageModes: [.v5]
)
