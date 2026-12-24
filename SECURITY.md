# Security Policy

## Supported Versions

| Version | FFmpeg Base | Supported |
| --- | --- | --- |
| `v7.1.1-lgpl.x` | FFmpeg `7.1.1` (LGPL v2.1) | Yes |
| `server-v8.1.4-x` | FFmpeg `8.1.4` (LGPL v2.1), media server executables | Yes |

## Security Design & Hardening

1. **Strict Scope & Zero-Secret Policy:**
   - This public repository contains exclusively LGPL v2.1 FFmpeg build scripts, unmodified canonical FFmpeg dynamic library packaging and thin C11/JNI/Swift/Kotlin media wrapper classes for the mobile apps, and build scripts for the media server's separate `ffmpeg`/`ffprobe` executables (`server/`).
   - No credentials, API tokens, OAuth secrets, cloud account IDs, user data, or proprietary application logic are stored in this repository.
   - `./verify_lgpl.sh` automatically scans tracked files and release binaries for accidental secret patterns and developer host paths.
2. **URI Validation & Protocol Allowlisting:**
   - `hb_probe_media_uri()` rejects control characters (CRLF header injection prevention), enforces an allowlist (`http://`, `https://`, `file://`, or absolute local paths), and rejects inline URI credentials (`user:pass@host`) and sensitive query parameters (`password=`, `access_token=`, `refresh_token=`, `client_secret=`, `token=`).
3. **Signed-Bundle Dynamic Library Loading (CWE-426 / CWE-427):**
   - Release iOS builds load `HanbamBridge.framework` strictly from the signed application bundle (`Bundle.main.privateFrameworksPath` / `@rpath`) and never consult environment-variable overrides or embedded compile-time source paths.
   - Android runtime builds load libraries strictly via `System.loadLibrary` from the APK's verified `jniLibs` directory and never fall back to relative working-directory paths.
4. **Compiler & Linker Hardening:**
   - Native binaries are compiled with `-fstack-protector-strong`, `-D_FORTIFY_SOURCE=2`, `-fPIC`, and `-ffile-prefix-map` path sanitization; Android ELF `.so` libraries additionally enable full RELRO, NX stack, and 16 KB page alignment (`-Wl,-z,relro,-z,now,-z,noexecstack,-z,max-page-size=16384`) and are stripped of host debug paths.

## Reporting a Vulnerability

Please report security issues privately through the official disclosure page at <https://fastutle.com/licenses/hanbam-player>. Do not open public GitHub issues containing exploit details or sensitive traces.
