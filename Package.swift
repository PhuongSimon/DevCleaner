// swift-tools-version: 5.8
import PackageDescription

let package = Package(
    name: "DevCleaner",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "DevCleaner", targets: ["DevCleaner"])],
    targets: [
        .target(name: "OldProjects"),
        .target(name: "PackageInventory"),
        .target(name: "SystemOverview"),
        .executableTarget(name: "DevCleaner", dependencies: ["OldProjects", "PackageInventory", "SystemOverview"]),
        .testTarget(name: "SystemOverviewTests", dependencies: ["SystemOverview"]),
        .target(name: "FixtureSupport", path: "Tests/FixtureSupport"),
        .testTarget(name: "OldProjectsTests", dependencies: ["OldProjects", "FixtureSupport"]),
        .testTarget(name: "PackageInventoryTests", dependencies: ["PackageInventory", "FixtureSupport"])
    ]
)
