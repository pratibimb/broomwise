// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Broomwise",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Broomwise", path: "Sources/Broomwise"),
        .testTarget(name: "BroomwiseTests", dependencies: ["Broomwise"], path: "Tests/BroomwiseTests")
    ]
)
