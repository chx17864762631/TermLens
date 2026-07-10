// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "TermLens",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "TermLens", targets: ["TermLens"])
    ],
    targets: [
        .executableTarget(
            name: "TermLens",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Security")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
