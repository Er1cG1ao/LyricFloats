// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LyricFloats",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LyricFloatsCore", targets: ["LyricFloatsCore"]),
    ],
    targets: [
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"])]),
        .target(name: "LyricFloatsCore", dependencies: ["CSQLite"]),
        .testTarget(name: "LyricFloatsCoreTests", dependencies: ["LyricFloatsCore", "CSQLite"]),
    ]
)

#if os(macOS)
package.products.append(.executable(name: "LyricFloats", targets: ["LyricFloats"]))
package.targets.append(.executableTarget(name: "LyricFloats", dependencies: ["LyricFloatsCore"], exclude: ["Resources"]))
#endif
