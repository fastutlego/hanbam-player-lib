# Media server FFmpeg executables

LGPL-2.1-or-later `ffmpeg` and `ffprobe` for the Hanbam media server on Windows, macOS and Linux.
The server starts them as separate programs; nothing here is linked into the server or the mobile apps.
The mobile libraries in the parent directory have their own version, flags and releases and are not affected.

| Target | Hardware H.264 | Without a GPU |
| --- | --- | --- |
| `windows-x64` | NVENC, QSV, AMF | Media Foundation software encoder (part of Windows) |
| `macos-arm64`, `macos-x64` | VideoToolbox | VideoToolbox software encoder (part of macOS) |
| `linux-x64` | NVENC, QSV, VAAPI | OpenH264 (`lib/libopenh264.so.8`) |
| `linux-arm64` | NVENC, VAAPI | OpenH264 (`lib/libopenh264.so.8`) |

Linux needs glibc 2.35 or newer (Ubuntu 22.04, Debian 12, Fedora 36). macOS needs 12.0 or newer.

## Build

```bash
server/install_deps.sh [windows-x64]   # Ubuntu as root, or macOS with Homebrew
server/build.sh linux-x64              # or linux-arm64, windows-x64, macos-arm64, macos-x64
server/make_samples.sh samples         # test clips, needs any full ffmpeg on PATH
server/verify.sh server/out/hanbam-server-ffmpeg-8.1.4-linux-x64 samples
```

`.github/workflows/server-ffmpeg.yml` does this for every target and runs the result on the matching OS (Intel Mac builds through Rosetta).

## Use from the server

Keep each package's files together: put `ffmpeg`, `ffprobe` and, on Linux, the `lib` folder in the
server's `tools/` folder. Ship `licenses/` and `BUILD_INFO.txt` with the product. On macOS the server
app must sign both executables with its own Developer ID before notarization.

## Release

Push a tag `server-v<FFmpeg version>-<build number>`, for example `server-v8.1.4-1`. When all tests pass,
the workflow publishes the packages, the complete corresponding source, `SHA256SUMS.txt` and build provenance.

The tag must match the version in `versions.env` and point to a commit on `develop`.

To update FFmpeg, change the version and commit in `versions.env`. The server opens files from
unknown origins, so follow FFmpeg's security releases promptly.

## License and patents

- No GPL or nonfree component is enabled; `verify.sh` fails the build otherwise. x264 and x265 are not included.
- Only the demuxers, decoders and filters the server needs are compiled in, and there is no network code.
- Unlike the mobile libraries, these executables contain software decoders for formats such as H.264,
  HEVC and AAC, because transcoding and speech extraction cannot work without them. Open-source licenses do
  not grant patent rights for these formats: confirm patent licensing before commercial distribution.
- OpenH264 is built from source, so Cisco's patent coverage for its own prebuilt binary does not apply to it.
  `lib/libopenh264.so.8` can be replaced with Cisco's binary of the same major version.
