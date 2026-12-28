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

What the operating systems decode sets the limits on Windows and macOS:

| | Windows | macOS |
| --- | --- | --- |
| H.264 | 8-bit 4:2:0 up to 4096x2304 | 8-bit 4:2:0; more depends on the Mac |
| HEVC | needs Microsoft's *HEVC Video Extensions* from the store | yes |
| AAC | LC and HE-AAC, up to 5.1 and 48 kHz | yes |
| AAC in LATM (some broadcasts) | no | no |

Windows N editions need the *Media Feature Pack*. Files a system cannot decode are still probed and can be sent
unconverted. `-hwaccel auto` lets Windows decode on the graphics chip; without it Windows uses the processor.

Both systems leave out what they cannot decode instead of guessing it: after a damaged spot the picture stands
still until the next key frame.

Linux needs glibc 2.35 or newer (Ubuntu 22.04, Debian 12, Fedora 36). macOS needs 12.0 or newer.

## Build

Everything is built locally, not on GitHub. All inputs are in this directory: upstream sources in
`third_party/` (checked against `SHA256SUMS` before use), our changes to them in `patches/`, test clips in `samples/`, and the scripts.
Only the compilers and build tools come from the package manager (`install_deps.sh`).

All targets on one Apple silicon Mac:

```bash
server/install_deps.sh        # Homebrew build tools; Xcode command line tools must be installed
brew install colima docker    # or any other Docker that can run linux/amd64 containers
colima start hanbam-build --activate=false --vm-type vz --vz-rosetta --cpu 12 --memory 16
export DOCKER_HOST="unix://$HOME/.colima/hanbam-build/docker.sock"
server/build_all.sh           # or only some: server/build_all.sh macos-arm64 linux-x64
```

One target on a matching machine (Linux and Windows targets need Ubuntu):

```bash
server/install_deps.sh [windows-x64]
server/build.sh linux-x64
server/verify.sh server/out/hanbam-server-ffmpeg-8.1.4-linux-x64 server/samples
```

`build_all.sh` tests the Intel Mac build through Rosetta. It checks the Windows build with Wine, which has no
Media Foundation encoder and no HEVC decoder, so before a release run `verify.sh` with the samples on a real Windows PC (Git Bash).
`make_samples.sh` shows how the test clips were made.

## Use from the server

Keep each package's files together: put `ffmpeg`, `ffprobe` and, on Linux, the `lib` folder in the
server's `tools/` folder. Ship `licenses/` and `BUILD_INFO.txt` with the product. On macOS the server
app must sign both executables with its own Developer ID before notarization.

## Release

On a clean checkout of `develop`, run `server/build_all.sh` and then `server/release.sh <build number>` with a
signed-in GitHub CLI. It checks that every package was built from that commit, then creates the tag
`server-v<FFmpeg version>-<build number>` and publishes the packages, the complete corresponding source and `SHA256SUMS.txt`.

To update FFmpeg or a library, change `versions.env` and run `server/update_sources.sh <name>` on Linux; it
downloads by commit or hash and rewrites `third_party/`. The server opens files from unknown origins, so follow
FFmpeg's security releases promptly.

Never commit signing certificates, keys, account names or other personal data: this repository is public.

## License and patents

- No GPL or nonfree component is enabled; `verify.sh` fails the build otherwise. x264 and x265 are not included.
- Only the demuxers, decoders and filters the server needs are compiled in, and there is no network code.
- **H.264, HEVC and AAC on Windows and macOS are left to the operating system.** The packages contain no
  decoder or encoder of their own for these three formats; `patches/ffmpeg.patch` adds the missing decoders
  that call VideoToolbox and Media Foundation, and `build.sh` and `verify.sh` fail if FFmpeg's own ones slip in.
  The Linux packages still contain them, because Linux has no such system component.
- Other formats with software decoders here (for example VC-1, E-AC-3, DTS, TrueHD) may be patented too.
  Open-source licenses do not grant patent rights, and using the operating system's codecs is not a legal
  opinion that no license is needed: confirm patent licensing before commercial distribution.
- OpenH264 is built from source, so Cisco's patent coverage for its own prebuilt binary does not apply to it.
  `lib/libopenh264.so.8` can be replaced with Cisco's binary of the same major version.
