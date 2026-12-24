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
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.1/libavutil.xcframework.zip",
            checksum: "42edcde7b10a88e43db0318187fe1b5c259a413e2e161bb4bc0eca2dcaed1229"
        ),
        .binaryTarget(
            name: "libswresample",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.1/libswresample.xcframework.zip",
            checksum: "69d32552ed82c186fd7dde05e227ed381dea4e70b59dc72df34a7e3af4dcc7b2"
        ),
        .binaryTarget(
            name: "libswscale",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.1/libswscale.xcframework.zip",
            checksum: "20df43b5f9f6f21345d42947bde57ac72a2c4d83422a64e66ccb20d803a98e6d"
        ),
        .binaryTarget(
            name: "libavcodec",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.1/libavcodec.xcframework.zip",
            checksum: "131dfe0f87c787131d9ef06ceacf9fb8b5aa652983511fae8f8b98f9cba6121d"
        ),
        .binaryTarget(
            name: "libavformat",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.1/libavformat.xcframework.zip",
            checksum: "c6bebd899b533e3a1a88aa157ed67e0559b891efe36e05865a99cf387c4432c1"
        ),
        .binaryTarget(
            name: "HanbamBridge",
            url: "https://github.com/fastutlego/hanbam-player-lib/releases/download/v7.1.1-lgpl.1/HanbamBridge.xcframework.zip",
            checksum: "046f874b0ec74fb36d970358482f4e1e25d8b6b42ed25c2aa3ecdb92bb8bae59"
        )
    ]
)
