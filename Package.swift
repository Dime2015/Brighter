// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Brighter",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Brighter", targets: ["Brighter"])
    ],
    targets: [
        .executableTarget(
            name: "Brighter",
            path: "Sources/Brighter",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
