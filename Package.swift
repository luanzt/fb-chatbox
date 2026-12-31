// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FBChat",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "FBChat", targets: ["FBChat"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.4"),
    ],
    targets: [
        .target(name: "FBChatCore"),
        .executableTarget(name: "FBChat", dependencies: [
            "FBChatCore",
            .product(name: "Sparkle", package: "Sparkle"),
        ]),
        .testTarget(name: "FBChatCoreTests", dependencies: ["FBChatCore"]),
    ]
)
