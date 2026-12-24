# hanbam-player-lib

Public **GNU Lesser General Public License Version 2.1 (LGPL v2.1)** library repository providing:
- Dynamically linked **FFmpeg `7.1.1`** canonical shared libraries (`libavutil`, `libswresample`, `libswscale`, `libavcodec`, `libavformat`),
- The pure-FFmpeg C11/JNI wrapper library (`HanbamBridge` / `libhanbam_bridge`), and
- Thin iOS Swift (`HanbamPlayerLib`) and Android Kotlin (`com.fastutle.hanbamplayer.player`) wrapper/loader classes.

The [`server/`](server/README.md) directory separately builds LGPL `ffmpeg`/`ffprobe` executables for the desktop media server. Everything below describes the mobile libraries only.

> Official License & Security Disclosure Page: <https://fastutle.com/licenses/hanbam-player>

## 1. LGPL v2.1 & Patent Compliance

- **License:** GNU Lesser General Public License v2.1 ([`LICENSE`](LICENSE)).
- **Dynamic Linking Only:** Built with `--disable-static --enable-shared --disable-gpl --disable-nonfree`. Static archive (`*.a`) linking is prohibited.
- **Unmodified Canonical Library Names:** `libavutil`, `libswresample`, `libswscale`, `libavcodec`, `libavformat`.
- **Patented Software Decoders Disabled:** `h264`, `hevc`, `vvc`, `aac`, `aac_fixed`, `aac_latm`, `truehd`, `mlp`, and `dca` software decoders are explicitly disabled in [`configure_flags.sh`](configure_flags.sh); hardware decoding of patented formats is delegated to OS APIs (`VideoToolbox`/`AudioToolbox` on iOS, `MediaCodec` on Android).
- **Corresponding Machine-Readable Source Code (LGPL v2.1 Sections 4 & 6):**
  The exact upstream `ffmpeg-7.1.1.tar.xz` source tarball (`SHA-256: 733984395e0dbbe5c046abda2dc49a5544e7e0e1e2366bba849222ae9e3a03b1`) is published alongside every prebuilt dynamic library archive on [GitHub Releases](https://github.com/fastutlego/hanbam-player-lib/releases).

## 2. Repository Layout

```text
hanbam-player-lib/
├── LICENSE                      # Full verbatim LGPL v2.1 license text
├── SECURITY.md                  # Security hardening & vulnerability reporting policy
├── .gitignore                   # Multi-platform secret & build artifact exclusions
├── configure_flags.sh           # Authoritative LGPL v2.1 FFmpeg configure flags
├── FFMPEG_UPSTREAM.env          # Pinned FFmpeg 7.1.1 source tarball URL & SHA-256
├── build_lgpl_ffmpeg.sh         # Reproducible cross-build script (macOS, iOS, Android)
├── verify_lgpl.sh               # LGPL, trademark, security, PII & C11 unit-test gate
├── Package.swift                # SwiftPM manifest (HanbamPlayerLib + binary targets)
├── native/                      # Pure-FFmpeg C11/JNI wrapper & C11 unit tests
├── ios/Sources/HanbamPlayerLib/ # Thin Swift C-ABI wrapper & technical codec formatter
├── android/src/main/java/       # Thin Kotlin JNI wrapper & dynamic library loader
└── server/                      # Media server ffmpeg/ffprobe executables (separate version & releases)
```

## 3. Reproducing & Verifying Locally

```bash
./verify_lgpl.sh
./build_lgpl_ffmpeg.sh
./verify_lgpl.sh --scan-binaries /tmp/hanbam-player-lib-build/out
```

Environment options:
- `TARGETS=all|macos|ios|android` (default: `all`)
- `HANBAM_LGPL_OUT=/path/to/output` (default: `/tmp/hanbam-player-lib-build/out`)
- `ANDROID_HOME` / `ANDROID_NDK_HOME` (Android NDK r28+ recommended for 16 KB page alignment)

## 4. Modifying and Relinking (LGPL v2.1 Section 6)

Users may modify FFmpeg `7.1.1`, rebuild interface-compatible dynamic libraries with `./build_lgpl_ffmpeg.sh`, and replace the dynamic libraries for personal use and debugging:

- **Android:** Replace `lib/<abi>/lib*.so` (`arm64-v8a` / `x86_64`) inside the APK preserving canonical unversioned SONAMEs, align with `zipalign -p 4`, and re-sign with `apksigner sign`.
- **iOS:** Replace `Frameworks/<lib>.framework/<lib>` inside the app bundle preserving `@rpath/<lib>.framework/<lib>`, and re-sign with your Apple Developer identity (`codesign --force --sign ...`).
