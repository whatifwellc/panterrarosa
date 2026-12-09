// swift-tools-version: 5.10
// Hero Editor for DevilutionX: SwiftUI front end over core/ (libdvlcore).
import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let coreBuild = root.appendingPathComponent("core/build").path

let package = Package(
    name: "HeroEditor",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CDvlCore", path: "Sources/CDvlCore"),
        .executableTarget(
            name: "HeroEditor",
            dependencies: ["CDvlCore"],
            linkerSettings: [
                .unsafeFlags(["-L\(coreBuild)", "-Xlinker", "-rpath", "-Xlinker", coreBuild,
                              "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
    ]
)
