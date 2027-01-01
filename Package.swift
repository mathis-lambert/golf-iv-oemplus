// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GolfIV",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")],
    targets: [
        .target(name: "GolfCore", resources: [.process("Resources")]),
        .target(name: "Tuning"),
        .target(name: "Agent"),
        .executableTarget(name: "golfiv", dependencies: ["Agent"], path: "Sources/CommandLine"),
        .target(name: "Connectors", dependencies: ["GolfCore"]),
        .executableTarget(
            name: "GolfApp",
            dependencies: ["GolfCore", "Connectors", "Tuning", "Agent", .product(name: "Sparkle", package: "Sparkle")],
            resources: [.process("Resources")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "TuningTests", dependencies: ["Tuning"]),
        .testTarget(name: "AgentTests", dependencies: ["Agent"]),
        .testTarget(name: "GolfTests", dependencies: ["GolfCore", "Connectors"]),
    ]
)
