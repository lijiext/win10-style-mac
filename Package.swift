// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WinFinder",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "WinFinder",
            path: "Sources/WinFinder",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Quartz"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("Security"),
            ]
        )
    ]
)
