// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Dobby",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "DobbyCore"),
        .executableTarget(name: "Dobby", dependencies: ["DobbyCore"]),
        .executableTarget(name: "DobbyHelper", dependencies: ["DobbyCore"]),
        // The live helper tests launch the DobbyHelper binary that `swift test` builds alongside.
        .testTarget(name: "DobbyCoreTests", dependencies: ["DobbyCore"]),
        .testTarget(name: "DobbyTests", dependencies: ["Dobby"]),
    ]
)
