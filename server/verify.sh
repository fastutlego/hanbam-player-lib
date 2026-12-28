#!/usr/bin/env bash
# Checks one packaged build before release.
#
#   server/verify.sh <package dir> [samples dir]
#
# License and dependency checks always run. With a samples directory (see
# make_samples.sh) it also performs the media server's real operations:
# probe, HLS transcode, HDR tone mapping, remux, speech extraction, subtitles, thumbnails.
# Set RUNNER=wine to run a Windows build on Linux.
set -euo pipefail

SERVER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG="$(cd "${1:?usage: verify.sh <package dir> [samples dir]}" && pwd)"
SAMPLES="${2:-}"; [[ -z "${SAMPLES}" ]] || SAMPLES="$(cd "${SAMPLES}" && pwd)"
fail() { echo "[FAIL] $*" >&2; exit 1; }
pass() { echo "[PASS] $*"; }

EXE=""; [[ -f "${PKG}/ffmpeg.exe" ]] && EXE=.exe
case "${PKG}" in
  *linux*) OS=linux ;; *windows*) OS=windows ;; *macos*) OS=macos ;; *) fail "Unknown platform: ${PKG}" ;;
esac
run() { local tool="$1"; shift; ${RUNNER:-} "${PKG}/${tool}${EXE}" "$@" </dev/null | tr -d '\r'; }

# 1. License of the executables and of the package
[[ -s "${PKG}/BUILD_INFO.txt" && -s "${PKG}/licenses/ffmpeg.txt" && -s "${PKG}/licenses/ffmpeg-notices.txt" ]] || fail "BUILD_INFO.txt or license texts missing"
for tool in ffmpeg ffprobe; do
  conf="$(run "${tool}" -hide_banner -buildconf)"
  grep -Eq -- '--enable-(gpl|nonfree|version3|libx264|libx265|libfdk)' <<<"${conf}" && fail "${tool}: forbidden configure option"
  grep -q -- '--disable-gpl' <<<"${conf}" || fail "${tool}: --disable-gpl missing"
  text="$(run "${tool}" -hide_banner -L | tr '\n' ' ')"
  grep -q 'GNU Lesser General Public License' <<<"${text}" || fail "${tool}: not reported as LGPL"
done
pass "LGPL-only configuration"

# 2. Only operating-system libraries may be needed at run time
BINARIES=("${PKG}/ffmpeg${EXE}" "${PKG}/ffprobe${EXE}")
[[ "${OS}" != linux ]] || BINARIES+=("${PKG}/lib/libopenh264.so.8")
OBJDUMP="$(command -v objdump || command -v llvm-objdump || true)"
[[ "${OS}" == macos || -n "${OBJDUMP}" ]] || fail "objdump or llvm-objdump is required"
for bin in "${BINARIES[@]}"; do
  case "${OS}" in
    linux)
      needed="$("${OBJDUMP}" -p "${bin}" | awk '/NEEDED/{print $2}')"
      allowed='^(libc|libm|libdl|libpthread|librt|libmvec|ld-linux-(x86-64|aarch64))\.so\.[0-9]+$|^libopenh264\.so\.8$' ;;
    macos)
      needed="$(otool -L "${bin}" | awk 'NR>1{print $1}')"
      allowed='^/(System/Library/Frameworks|usr/lib)/' ;;
    windows)
      needed="$("${OBJDUMP}" -p "${bin}" | awk '/DLL Name/{print tolower($3)}')"
      allowed='^(kernel32|user32|gdi32|advapi32|ole32|oleaut32|shell32|shlwapi|psapi|bcrypt|msvcrt|ucrtbase|uuid|version|cfgmgr32|setupapi|strmiids|mfuuid|mfplat|d3d11|dxgi|dxva2|d3d9|avicap32|api-ms-win-[a-z0-9-]+)\.dll$' ;;
  esac
  [[ -n "${needed}" ]] || fail "${bin##*/}: could not read dependencies"
  extra="$(grep -Ev "${allowed}" <<<"${needed}" || true)"
  [[ -z "${extra}" ]] || fail "${bin##*/}: unexpected dependency: ${extra}"
done
pass "No unexpected shared library dependency"

# 3. No build machine paths
for bin in "${BINARIES[@]}" "${PKG}/BUILD_INFO.txt"; do
  leaks="$(LC_ALL=C grep -aEo '/(Users|home)/[A-Za-z0-9._-]+/|[A-Za-z0-9._/-]*(hanbam-server-ffmpeg/(src|build|deps)|deps-(linux|windows|macos)-)[A-Za-z0-9._/-]*' "${bin}" | sort -u || true)"
  [[ -z "${leaks}" ]] || fail "Build path leaked into ${bin##*/}: ${leaks}"
done
pass "No build machine path embedded"

# 4. Components the server relies on; nothing that can open the network
has() { # list option, names...
  local list="$1" name out; shift
  out="$(run ffmpeg -hide_banner "-${list}")"
  for name in "$@"; do
    awk -v n="${name}" '{for(i=1;i<=NF&&i<=3;i++){k=split($i,p,",");for(j=1;j<=k;j++)if(p[j]==n)f=1}}END{exit !f}' <<<"${out}" || fail "Missing in -${list}: ${name}"
  done
}
protocols="$(run ffmpeg -hide_banner -protocols | awk '/^  /{print $1}' | sort -u | tr '\n' ' ')"
[[ "${protocols}" == "file pipe " ]] || fail "Unexpected protocols: ${protocols}"
case "${OS}:${PKG}" in
  linux:*arm64) CODECS=(h264 hevc aac); AAC=aac; ENCODERS=(libopenh264 h264_vaapi h264_nvenc); SOFT=(libopenh264) ;;
  linux:*) CODECS=(h264 hevc aac); AAC=aac; ENCODERS=(libopenh264 h264_vaapi h264_nvenc h264_qsv); SOFT=(libopenh264) ;;
  windows:*) CODECS=(h264_mf hevc_mf aac_mf); AAC=aac_mf; ENCODERS=(h264_mf h264_nvenc h264_qsv h264_amf); SOFT=(h264_mf) ;;
  macos:*) CODECS=(h264_vt hevc_vt aac_at); AAC=aac_at; ENCODERS=(h264_videotoolbox); SOFT=(h264_videotoolbox -allow_sw 1) ;;
esac
has encoders "${ENCODERS[@]}" "${AAC}" mjpeg srt pcm_s16le wrapped_avframe
has decoders wrapped_avframe "${CODECS[@]}" av1 libdav1d vp8 vp9 mpeg1video mpeg2video mpeg4 msmpeg4 wmv3 vc1 rv40 theora mjpeg png \
  ac3 eac3 dca truehd mp3float mp2float flac alac opus vorbis wmav2 ape wavpack subrip ass webvtt mov_text sami pgssub
has muxers hls mpegts mp4 srt wav image2pipe null
has demuxers mov matroska avi asf flv mpegts mpeg mpegvideo ogg mp3 aac flac wav w64 aiff ape wv rm srt ass webvtt sami lavfi
has filters scale format hwupload yadif zscale tonemap aresample aformat color
has bsfs h264_mp4toannexb hevc_mp4toannexb aac_adtstoasc extract_extradata
if [[ "${OS}" != linux ]]; then
  # Windows and macOS decode and encode these themselves, see configure_flags.sh.
  for name in h264 hevc aac aac_latm aac_fixed; do
    ! run ffmpeg -hide_banner -decoders | awk -v n="${name}" '$2==n{f=1}END{exit !f}' || fail "FFmpeg's own ${name} decoder present"
  done
  ! run ffmpeg -hide_banner -encoders | awk '$2=="aac"{f=1}END{exit !f}' || fail "FFmpeg's own aac encoder present"
  pass "H.264, HEVC and AAC are left to the operating system"
fi
pass "Required components present, protocols limited to file and pipe"

[[ -n "${SAMPLES}" ]] || { echo "[OK] ${PKG##*/} (no samples: operation tests skipped)"; exit 0; }

# 5. The server's real operations
export MSYS2_ARG_CONV_EXCL='*' # Git Bash: paths are converted by native() below, leave arguments alone
TMP="$(mktemp -d)"; trap 'rm -rf "${TMP:?}"' EXIT
native() { if [[ -n "${RUNNER:-}" ]]; then winepath -w "$1" 2>/dev/null; elif command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
ff() { ${RUNNER:-} "${PKG}/ffmpeg${EXE}" -y -hide_banner -loglevel error -nostdin "$@" </dev/null; }
probe() { run ffprobe -v error -of csv=p=0 "$@"; }
in_() { native "${SAMPLES}/$1"; }
out_() { native "${TMP}/$1"; }

# On Windows HEVC comes from an extension that may not be installed.
NO_HEVC=""
if [[ "${OS}" == windows ]] && ! ff -i "$(in_ hevc-ac3.mkv)" -map 0:v -frames:v 1 -f null - 2>/dev/null; then
  NO_HEVC=1; echo "[NOTE] No HEVC decoder in this Windows (HEVC Video Extensions): HEVC clips are only probed"
fi

# Every correct decoder produces the same picture, whoever wrote it.
exact() { # sample, pixel format, expected SHA-256 of all frames
  local got; got="$(ff -i "$(in_ "$1")" -map 0:v -fps_mode passthrough -pix_fmt "$2" -f rawvideo pipe:1 | sha256)"
  [[ "${got}" == "$3" ]] || fail "decoding $1: unexpected picture (${got})"
}
sha256() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi | cut -d' ' -f1; }
exact h264-aac.mp4 yuv420p 4500118cd9c825b1d394802cbde6281fd2c50f0d5cb45626403b5e3f28159b78
[[ -n "${NO_HEVC}" ]] || { exact hevc-ac3.mkv yuv420p 3e8607a42c60f50c01188b61010941e124a363ea200a230dec6f0cb58cede101; exact hdr10-dca.mkv yuv420p10le 7e45efee082eb56b8a4fe8ae5507116ed33537c9efe1e2f074c1613de373ff0e; }
pass "Decoded pictures are exact"

# HWACCEL=none tests software decoding only, for machines whose video decoder does not work.
for f in "${SAMPLES}"/*.{mp4,mkv,webm,avi,ts,wmv}; do
  name="$(basename "${f}")"; src="$(in_ "${name}")"
  [[ -n "$(probe -show_entries stream=codec_name "${src}")" ]] || fail "probe ${name}"
  [[ -z "${NO_HEVC}" || "${name}" != h*-ac3.mkv && "${name}" != hdr10* ]] || continue
  filter="scale=-2:240,format=yuv420p"
  [[ "${name}" != hdr10* ]] || filter="zscale=t=linear:npl=100,tonemap=hable,zscale=p=bt709:t=bt709:m=bt709:r=tv,${filter}"
  mkdir -p "${TMP}/${name}"
  hls="$(native "${TMP}/${name}")"
  ff -protocol_whitelist file,pipe -hwaccel "${HWACCEL:-auto}" -i "file:${src}" -map 0:v:0 -map 0:a:0 -vf "${filter}" \
    -c:v "${SOFT[@]}" -b:v 1M -maxrate 2M -bufsize 2M -g 1000 -force_key_frames "expr:gte(t,n_forced*2)" \
    -c:a "${AAC}" -b:a 192k -ac 2 -ar 48000 -f hls -hls_time 2 -hls_list_size 0 -hls_playlist_type vod \
    -hls_flags temp_file+independent_segments -hls_segment_type fmp4 -hls_fmp4_init_filename init.mp4 \
    -hls_segment_options movflags=+frag_discont+skip_sidx -hls_segment_filename "${hls}/%d.m4s" "${hls}/index.m3u8" \
    || fail "HLS transcode of ${name}"
  segments="$(find "${TMP}/${name}" -name '*.m4s' | wc -l | tr -d ' ')"
  [[ "${segments}" -ge 2 ]] || fail "${name}: expected at least 2 segments, got ${segments} (forced keyframes ignored?)"
  cat "${TMP}/${name}/init.mp4" $(ls "${TMP}/${name}"/*.m4s | sort -V) > "${TMP}/joined.mp4"
  frames="$(probe -count_frames -select_streams v -show_entries stream=codec_name,nb_read_frames "$(out_ joined.mp4)")"
  frames="${frames%,}"; count="${frames##*,}"
  [[ "${frames}" == h264,* && "${count}" -ge 90 && "${count}" -le 100 ]] || fail "${name}: bad output (${frames})"
  pass "HLS transcode ${name} (${segments} segments, ${count} frames)"
done

ff -i "$(in_ h264-aac.mp4)" -map 0 -c copy -f mpegts "$(out_ remux.ts)" || fail "remux"
ff -i "$(in_ hevc-ac3.mkv)" -map 0:a -af aresample=async=1:first_pts=0 -ac 1 -ar 16000 -c:a pcm_s16le "$(out_ speech.wav)" || fail "speech extraction"
[[ "$(probe -show_entries stream=codec_name,sample_rate,channels "$(out_ speech.wav)")" == "pcm_s16le,16000,1" ]] || fail "speech format"
ff -i "$(in_ h264-aac.mp4)" -map 0:v -frames:v 1 -vf scale=480:-2 -c:v mjpeg -q:v 5 -pix_fmt yuvj420p -f image2pipe pipe:1 > "${TMP}/thumb.jpg" || fail "thumbnail"
[[ "$(head -c 2 "${TMP}/thumb.jpg" | od -An -tx1 | tr -d ' \n')" == ffd8 ]] || fail "thumbnail is not a JPEG"
ff -sub_charenc CP949 -i "$(in_ korean-cp949.smi)" -f srt "$(out_ sub.srt)" || fail "subtitle conversion"
grep -q '안녕하세요' "${TMP}/sub.srt" || fail "Korean subtitle text lost"
# Low rates in ADTS may be HE-AAC, which the systems must be told apart from its header.
ff -i "$(in_ aac-24k.aac)" -ac 1 -ar 16000 -c:a pcm_s16le -f s16le "$(out_ low.pcm)" || fail "AAC at a low rate"
size="$(wc -c < "${TMP}/low.pcm" | tr -d ' ')"
[[ "${size}" -ge 124000 && "${size}" -le 136000 ]] || fail "AAC at a low rate: ${size} bytes instead of about 128000"
pass "Remux, speech extraction, thumbnail and Korean subtitle conversion"
if ff -i "http://127.0.0.1:9/x.mp4" -f null - 2>/dev/null; then fail "Network input accepted"; fi
pass "Network input refused"
echo "[OK] ${PKG##*/}"
