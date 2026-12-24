// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DeskHUD",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "DeskHUD",
            path: "Sources/DeskHUD",
            linkerSettings: [.linkedFramework("IOKit")]
        )
    ]
)
