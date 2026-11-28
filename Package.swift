// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MediaVault",
    defaultLocalization: "fr",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MediaVault", targets: ["MediaVault"]),
    ],
    targets: [
        .target(name: "MediaVaultCore"),
        .executableTarget(name: "MediaVault", dependencies: ["MediaVaultCore"]),
        .testTarget(name: "MediaVaultCoreTests", dependencies: ["MediaVaultCore"]),
    ]
)
