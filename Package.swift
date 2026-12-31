// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacPip",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MacPip", targets: ["MacPip"])
    ],
    targets: [
        .executableTarget(
            name: "MacPip",
            path: "Sources/MacPip",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "MacPipTests",
            dependencies: ["MacPip"],
            path: "Tests/MacPipTests"
        )
    ]
)
