// swift-tools-version: 5.8
import PackageDescription

let package = Package(
    name: "InvisibleReader",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "InvisibleReader", targets: ["InvisibleReaderApp"]),
    ],
    targets: [
        .executableTarget(
            name: "InvisibleReaderApp",
            path: "Sources/InvisibleReaderApp",
            linkerSettings: [
                .linkedFramework("WebKit"),
            ]
        ),
    ]
)
