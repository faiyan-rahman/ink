// swift-tools-version: 6.1
//
// InkApp: ALLE SwiftUI-Views. Wird von beiden Hüllen eingebunden:
//   - Shells/xtool: xtool, per USB aufs iPad (aktuell die einzige Hülle)
//   - Shells/Xcode (später, braucht macOS): XcodeGen-Projekt, Mac Catalyst, TestFlight
//
// Regeln, damit es in beiden baut:
//   * nur SwiftUI (+ UIKit/PencilKit über UIViewRepresentable)
//   * Ressourcen nur über `resources:` hier + `Bundle.module` (keine .xcassets)
//   * nur Quellcode-Abhängigkeiten (keine binaryTargets/XCFrameworks)
//   * Mac-spezifisches in `#if targetEnvironment(macCatalyst)`
import PackageDescription

let package = Package(
    name: "InkApp",
    defaultLocalization: "de",
    platforms: [
        .iOS(.v17),
        .macCatalyst(.v17),
        .macOS(.v14), // nur damit die Plattform-Versionen zu den Abhängigkeiten passen
    ],
    products: [
        .library(name: "InkApp", targets: ["InkApp"]),
    ],
    dependencies: [
        .package(path: "../InkCore"),
        .package(path: "../InkSync"),
    ],
    targets: [
        .target(
            name: "InkApp",
            dependencies: [
                .product(name: "InkCore", package: "InkCore"),
                .product(name: "InkSync", package: "InkSync"),
            ],
            resources: [
                .process("Resources"),
            ]
        ),
    ]
)
