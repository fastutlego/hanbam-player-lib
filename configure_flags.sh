#!/usr/bin/env bash
# Authoritative LGPL v2.1 FFmpeg configure flags for Hanbam-player.
# Patented SW decoders are strictly disabled; OS hardware decoders handle them.

# Canonical shared library names preserved unmodified.
export FFMPEG_CANONICAL_LIBS=("libavutil" "libswresample" "libswscale" "libavcodec" "libavformat")

export FFMPEG_LGPL_FLAGS=(
  "--disable-static"
  "--enable-shared"
  "--disable-gpl"
  "--disable-nonfree"
  "--disable-programs"
  "--disable-doc"
  "--disable-everything"
  "--enable-swresample"
  "--enable-swscale"
  "--enable-avformat"
  "--enable-avcodec"
  "--enable-avutil"
  "--enable-protocol=file,http,https,tls,tcp"
  "--enable-demuxer=matroska,mov,mp4,m4a,3gp,3g2,mj2,mpegts,ogg,flac,wav,srt,ass,webvtt"
  "--enable-decoder=vp8,vp9,av1,opus,vorbis,flac,pcm_s16le,pcm_s24le,pcm_f32le,subrip,ass,ssa,webvtt"
  "--disable-decoder=h264,hevc,vvc,aac,aac_fixed,aac_latm,truehd,mlp,dca"
)

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  printf '%s\n' "${FFMPEG_LGPL_FLAGS[@]}"
fi
