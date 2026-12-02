// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "JSONSchema",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "JSONSchema", targets: ["JSONSchema"]),
    ],
    targets: [
        .target(name: "JSONSchema"),
        .executableTarget(
            name: "Benchmark",
            dependencies: ["JSONSchema"]
        ),
        .testTarget(
            name: "JSONSchemaTests",
            dependencies: ["JSONSchema"],
            resources: [.copy("Conformance")]
        ),
    ]
)
