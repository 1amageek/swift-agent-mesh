// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "swift-agent-mesh",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "AgentMesh", targets: ["AgentMesh"]),
    ],
    dependencies: [
    ],
    targets: [
        .target(name: "AgentMesh"),
        .testTarget(
            name: "AgentMeshTests",
            dependencies: ["AgentMesh"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
