// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CursorFastProxy",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CursorFastProxyCore", targets: ["CursorFastProxyCore"]),
        .executable(name: "CursorFastProxy", targets: ["CursorFastProxy"]),
    ],
    targets: [
        .target(
            name: "CursorFastProxyCore",
            path: "Sources/CursorFastProxyCore"
        ),
        .executableTarget(
            name: "CursorFastProxy",
            dependencies: ["CursorFastProxyCore"],
            path: "Sources/CursorFastProxy",
            exclude: [
                "Resources/Info.plist",
                "Resources/Fonts/OFL-PressStart2P.txt",
                "Resources/Fonts/OFL-Silkscreen.txt",
                "Resources/AppIcon.icns",
                "Resources/AppIcon.png",
            ],
            resources: [
                .copy("Resources/Fonts/PressStart2P-Regular.ttf"),
                .copy("Resources/Fonts/Silkscreen-Regular.ttf"),
                .copy("Resources/bootstrap-vps.sh"),
                .copy("Resources/teardown-vps.sh"),
                .copy("Resources/nyan.png"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .executableTarget(
            name: "CursorFastProxyTests",
            dependencies: ["CursorFastProxyCore"],
            path: "Tests/CursorFastProxyCoreTests"
        ),
    ]
)
