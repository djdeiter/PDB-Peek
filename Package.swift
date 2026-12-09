// swift-tools-version: 5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "MoleculeCore"),
    // The shared viewer (SceneKit). The Xcode targets compile these files directly; SwiftPM builds them only so tests can run headlessly.
    .target(name: "Viewer", dependencies: ["MoleculeCore"]),
    .executableTarget(name: "MoleculeCheck", dependencies: ["MoleculeCore"]),
    .testTarget(name: "MoleculeCoreTests", dependencies: ["MoleculeCore"]),
    .testTarget(name: "ViewerTests", dependencies: ["Viewer", "MoleculeCore"])
]
let package = Package(name: "PDBPeek", platforms: [.macOS(.v13)], products: [
    .library(name: "MoleculeCore", targets: ["MoleculeCore"]),
    .executable(name: "molecule-check", targets: ["MoleculeCheck"])
], targets: targets)
