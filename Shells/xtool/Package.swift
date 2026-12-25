// swift-tools-version: 6.1
//
// Fs xtool-Hülle. Enthält nur den @main-Einstieg; alles andere kommt aus
// Packages/InkApp. xtool erwartet genau EIN Library-Produkt = die App.
import PackageDescription

let package = Package(
    name: "EsroNote",
    platforms: [
        .iOS(.v17),
        .macOS(.v14), // muss zu den Abhängigkeiten passen (siehe InkApp/Package.swift)
    ],
    products: [
        .library(name: "EsroNote", targets: ["EsroNote"]),
    ],
    dependencies: [
        // Lokale Abhängigkeit: Änderungen in InkApp landen beim nächsten
        // `xtool dev` sofort in der App – kein Versions-Bumping nötig.
        .package(path: "../../Packages/InkApp"),
    ],
    targets: [
        .target(
            name: "EsroNote",
            dependencies: [
                .product(name: "InkApp", package: "InkApp"),
            ]
        ),
    ]
)
