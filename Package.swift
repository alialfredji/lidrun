// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "lidrun",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "lidrun", targets: ["lidrun"]),
        .executable(name: "LidrunMenu", targets: ["LidrunMenu"]),
    ],
    targets: [
        .target(name: "LidrunCore", linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "lidrun", dependencies: ["LidrunCore"]),
        .executableTarget(name: "LidrunMenu", dependencies: ["LidrunCore"]),
        .testTarget(name: "LidrunCoreTests", dependencies: ["LidrunCore"]),
    ]
)
