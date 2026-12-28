#!/usr/bin/env bash
# Creates short synthetic test clips for verify.sh with any full FFmpeg on PATH
# (for example Ubuntu's package). That FFmpeg is a test tool and is never shipped.
set -euo pipefail
DIR="${1:?usage: make_samples.sh <dir>}"; mkdir -p "${DIR}"
ff() { ffmpeg -y -hide_banner -loglevel error -nostdin "$@"; }
V=(-f lavfi -i testsrc2=s=640x360:r=24:d=4) A=(-f lavfi -i sine=440:r=48000:d=4)
ff "${V[@]}" "${A[@]}" -c:v libx264 -g 48 -pix_fmt yuv420p -c:a aac -ac 2 "${DIR}/h264-aac.mp4"
ff "${V[@]}" "${A[@]}" -c:v libx265 -x265-params log-level=error -pix_fmt yuv420p -c:a ac3 -ac 6 "${DIR}/hevc-ac3.mkv"
ff "${V[@]}" "${A[@]}" -c:v libx265 -pix_fmt yuv420p10le -c:a dca -strict -2 -ac 6 \
  -x265-params "log-level=error:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400" \
  -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc "${DIR}/hdr10-dca.mkv"
ff "${V[@]}" "${A[@]}" -c:v libsvtav1 -preset 12 -pix_fmt yuv420p10le -c:a libopus "${DIR}/av1-opus.webm" 2>/dev/null
ff "${V[@]}" "${A[@]}" -c:v libvpx-vp9 -deadline realtime -cpu-used 8 -c:a libvorbis -ac 2 "${DIR}/vp9-vorbis.webm"
ff "${V[@]}" "${A[@]}" -c:v mpeg4 -vtag XVID -c:a libmp3lame "${DIR}/mpeg4-mp3.avi"
ff "${V[@]}" "${A[@]}" -c:v mpeg2video -c:a mp2 "${DIR}/mpeg2-mp2.ts"
ff "${V[@]}" "${A[@]}" -c:v wmv2 -c:a wmav2 "${DIR}/wmv2-wmav2.wmv"
ff "${A[@]}" -c:a flac "${DIR}/audio.flac"
ff "${A[@]}" -c:a aac -ac 1 -ar 24000 -f adts "${DIR}/aac-24k.aac"
printf '<SAMI><BODY><SYNC Start=500><P Class=KRCC>안녕하세요<SYNC Start=2500><P Class=KRCC>&nbsp;</BODY></SAMI>\n' | iconv -f UTF-8 -t CP949 > "${DIR}/korean-cp949.smi"
