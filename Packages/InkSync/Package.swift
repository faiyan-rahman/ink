// swift-tools-version: 6.1
//
// InkSync: alles, was mit dem Backend redet (supabase-swift) und später die
// Offline-Queue (SwiftData). Nur Apple-Plattformen.
import PackageDescription

let package = Package(
    name: "InkSync",
    platforms: [
        .iOS(.v17),
        .macCatalyst(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "InkSync", targets: ["InkSync"]),
    ],
    dependencies: [
        .package(path: "../InkCore"),
        // "upToNextMinor": 2.55.x-Bugfixes ja, neue Minor-Versionen erst nach
        // bewusstem Update. Package.resolved committen, damit alle Hüllen exakt
        // dieselbe Version bauen.
        .package(url: "https://github.com/supabase/supabase-swift.git", .upToNextMinor(from: "2.55.6")),
    ],
    targets: [
        .target(
            name: "InkSync",
            dependencies: [
                "InkCore",
                .product(name: "Supabase", package: "supabase-swift"),
            ]
        ),
    ]
)
