// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SweepMac",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SweepMac",
            path: "Sources/SweepMac"
        )
    ]
)
