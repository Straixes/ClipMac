// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClipMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ClipMac", targets: ["ClipMac"])
    ],
    targets: [
        .executableTarget(
            name: "ClipMac",
            path: "Sources/ClipMac",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("IOKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ImageIO"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("AVFoundation")
            ]
        )
    ]
)
