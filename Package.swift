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
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.3/libavutil.xcframework.zip",
            checksum: "23c81c1f106d14c9ed5396e94dc304b21075427289a59cfb0ab1443785e0a27a"
        ),
        .binaryTarget(
            name: "libswresample",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.3/libswresample.xcframework.zip",
            checksum: "a571bb42a3bde98cac1f73104726078e6e47412523b58c85864636eaf80ae95a"
        ),
        .binaryTarget(
            name: "libswscale",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.3/libswscale.xcframework.zip",
            checksum: "a3422a03ac9ec416ec54d29747e3841483c17eb8106184ec2cedb081a7753502"
        ),
        .binaryTarget(
            name: "libavcodec",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.3/libavcodec.xcframework.zip",
            checksum: "b99437a7cf7898b2dc41512c0a82eaaa8527d18d09aa358dba3edcd45325fa9a"
        ),
        .binaryTarget(
            name: "libavformat",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.3/libavformat.xcframework.zip",
            checksum: "9516f19b262b68d810c09820fa5ca69bce3a81958378d3eddd01bed76df03d79"
        ),
        .binaryTarget(
            name: "HanbamBridge",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.3/HanbamBridge.xcframework.zip",
            checksum: "8d9def78a61f33c8a10013530f8c39bc2f5e2e35cdebdd2d9ed9918e21805136"
        )
    ]
)
