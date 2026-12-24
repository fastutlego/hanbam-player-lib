# hanbam-player-lib

Public **GNU Lesser General Public License Version 2.1 (LGPL v2.1)** library repository providing the dynamically linked FFmpeg `7.1.1` shared libraries (`libavutil`, `libswresample`, `libswscale`, `libavcodec`, `libavformat`), the pure-FFmpeg C11/JNI bridge (`HanbamBridge` / `libhanbam_bridge`), and thin Swift/Kotlin wrapper classes consumed by **Hanbam-player** (`com.fastutle.hanbamplayer`).

> Official License & Disclosure Page: <https://fastutle.com/licenses/hanbam-player>

## What Is Included (LGPL v2.1)

- **FFmpeg `7.1.1` Dynamic Libraries & Build Configuration:**
  - [`configure_flags.sh`](configure_flags.sh): Strict `--disable-static --enable-shared --disable-gpl --disable-nonfree` with patented software decoders (`h264`, `hevc`, `vvc`, `aac`, `aac_fixed`, `aac_latm`, `truehd`, `mlp`, `dca`) disabled (hardware decoding is delegated to OS `VideoToolbox`/`AudioToolbox` and Android `MediaCodec`).
  - [`build_lgpl_ffmpeg.sh`](build_lgpl_ffmpeg.sh): Reproducible cross-build script for macOS (`arm64`), iOS (`.xcframework`: `ios-arm64` + `ios-arm64-simulator`), and Android (`.so`: `arm64-v8a` + `x86_64`, 16 KB page size, canonical unversioned SONAMEs).
  - Corresponding `ffmpeg-7.1.1.tar.xz` source tarball (`SHA-256: 733984395e0dbbe5c046abda2dc49a5544e7e0e1e2366bba849222ae9e3a03b1`) published directly alongside all prebuilt dynamic library archives on [GitHub Releases](https://github.com/fastutlego/hanbam-player-lib/releases).
- **Pure-FFmpeg C11/JNI Wrapper (`native/`):**
  - `native/include/hanbam_ffmpeg_bridge.h`, `native/src/hanbam_ffmpeg_bridge.c`, `native/src/hanbam_ffmpeg_jni.c`, `native/tests/test_ffmpeg_wrapper.c`
- **Thin iOS Swift Wrappers (`ios/Sources/HanbamPlayerLib/` & `Package.swift`):**
  - `HanbamFFmpegBridge.swift`, `TechnicalCodecBadge.swift`
- **Thin Android Kotlin Wrappers (`android/src/main/java/com/fastutle/hanbamplayer/player/`):**
  - `CodecBadgeFormatter.kt`, `NativeFFmpegLoader.kt`, `NativeFFmpegBridge.kt`

## Verification & Rebuilding from Source

```bash
./verify_lgpl.sh
./build_lgpl_ffmpeg.sh
```

## Modifying & Relinking Under LGPL v2.1 Section 6

1. **Android:** Rebuild `TARGETS=android ./build_lgpl_ffmpeg.sh`, replace `lib/<abi>/lib*.so` inside the APK preserving canonical unversioned SONAMEs, align (`zipalign -p 4`), and sign (`apksigner sign`).
2. **iOS:** Rebuild `TARGETS=ios ./build_lgpl_ffmpeg.sh`, replace `Frameworks/<lib>.framework/<lib>` inside `HanbamPlayer.app`, and re-sign with your Apple Developer identity for user-device debugging in accordance with LGPL v2.1 Section 6.
