// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ampera",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CAmperaBridge",
            path: "Sources/CAmperaBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Foundation"),
            ]
        ),
        .executableTarget(
            name: "Ampera",
            dependencies: ["CAmperaBridge"],
            path: "Sources/Ampera",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
    ]
)
