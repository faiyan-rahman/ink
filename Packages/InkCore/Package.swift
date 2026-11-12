// swift-tools-version: 6.1
//
// InkCore: reine Logik ohne UIKit/PencilKit/SwiftData/Supabase.
// Deshalb baut und testet es auch unter Linux (WSL): `swift test`.
import PackageDescription

let package = Package(
    name: "InkCore",
    platforms: [
        .iOS(.v17),
        .macCatalyst(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "InkCore", targets: ["InkCore"]),
    ],
    targets: [
        .target(name: "InkCore"),
        .testTarget(name: "InkCoreTests", dependencies: ["InkCore"]),
    ]
)
