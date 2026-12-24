// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "HanbamPlayerLib",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HanbamPlayerLib",
            targets: ["HanbamPlayerLib"]
        ),
        .library(
            name: "HanbamFFmpegBinaries",
            targets: ["libavutil", "libswresample", "libswscale", "libavcodec", "libavformat", "HanbamBridge"]
        )
    ],
    targets: [
        .target(
            name: "HanbamPlayerLib",
            path: "ios/Sources/HanbamPlayerLib"
        ),
        .binaryTarget(
            name: "libavutil",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.2/libavutil.xcframework.zip",
            checksum: "d01d6dc455b1ad0455b9b6701500b007a749e3d3e625d58988d6439133ab4e99"
        ),
        .binaryTarget(
            name: "libswresample",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.2/libswresample.xcframework.zip",
            checksum: "12fbd579f0c4f7324b531c9eb37454a1f08ed4709f5cd393fffe8b1b64ad3e61"
        ),
        .binaryTarget(
            name: "libswscale",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.2/libswscale.xcframework.zip",
            checksum: "47100584b0e731355a8ec34880b27541c8b0d37cfff1283e1d2a4ca16df847bd"
        ),
        .binaryTarget(
            name: "libavcodec",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.2/libavcodec.xcframework.zip",
            checksum: "d9691b97bad0d1af9433e6139ae75998f73ee455c926c12465067932bb08e804"
        ),
        .binaryTarget(
            name: "libavformat",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.2/libavformat.xcframework.zip",
            checksum: "eadd4ae13b3c2e6ab662ba00c12e8baeb879fe55e0060a141f3d3f02a5bb4d9f"
        ),
        .binaryTarget(
            name: "HanbamBridge",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.2/HanbamBridge.xcframework.zip",
            checksum: "1a86c605cd700a4fa300a8d28530f88f677d5a1ca977f44489ec36f4f7bf105e"
        )
    ]
)
