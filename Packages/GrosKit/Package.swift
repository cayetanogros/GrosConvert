// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "GrosKit",
    defaultLocalization: "es",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "GrosCore", targets: ["GrosCore"]),
    ],
    dependencies: [
        // libwebp (Google, BSD-3-Clause) packaged for SwiftPM. ImageIO cannot write WebP.
        .package(url: "https://github.com/SDWebImage/libwebp-Xcode.git", from: "1.6.0"),
        // libavif (BSD-2-Clause) + libaom (BSD-2-Clause + AOM patent license). Only used when ImageIO cannot write AVIF.
        .package(url: "https://github.com/SDWebImage/libavif-Xcode.git", from: "1.0.0"),
    ],
    targets: [
        // lodepng (zlib license), vendored: palette (indexed) PNG output with tRNS, which ImageIO cannot produce.
        .target(
            name: "CLodePNG",
            path: "Sources/CLodePNG",
            exclude: ["LICENSE"],
            cSettings: [.define("LODEPNG_NO_COMPILE_CPP"), .unsafeFlags(["-O3"])]
        ),
        .target(
            name: "GrosCore",
            dependencies: [
                "CLodePNG",
                .product(name: "libwebp", package: "libwebp-Xcode"),
                .product(name: "libavif", package: "libavif-Xcode"),
            ],
            linkerSettings: [.linkedLibrary("z")]
        ),
        .testTarget(
            name: "GrosCoreTests",
            dependencies: ["GrosCore"]
        ),
    ]
)
