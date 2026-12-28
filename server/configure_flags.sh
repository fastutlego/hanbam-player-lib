#!/usr/bin/env bash
# FFmpeg configure flags for the media server executables (ffmpeg, ffprobe).
#
# This is an allowlist: anything not named here is not compiled in. The server
# opens arbitrary user files, so unused parsers are attack surface.
# Independent of ../configure_flags.sh, which governs the mobile libraries.

join() { local IFS=,; echo "$*"; }

SERVER_DEMUXERS=(
  matroska mov mpegts mpegps mpegvideo m4v avi asf flv ogg rm h264 hevc
  mp3 aac ac3 eac3 flac wav w64 aiff caf ape wv tta tak dsf amr au
  srt ass webvtt sami microdvd subviewer mpl2 vobsub sup
  image2 image2pipe image_jpeg_pipe image_png_pipe image_webp_pipe
)
# H.264, HEVC and AAC are missing here on purpose, see the platform lists below.
SERVER_DECODERS=(
  av1 libdav1d vp6 vp6a vp6f vp7 vp8 vp9
  mpeg1video mpeg2video mpegvideo mpeg4 msmpeg4v1 msmpeg4v2 msmpeg4v3 h263 h263i h263p flv
  vc1 wmv1 wmv2 wmv3 rv10 rv20 rv30 rv40 theora svq1 svq3 cinepak
  mjpeg prores dnxhd dvvideo rawvideo wrapped_avframe png bmp gif webp
  ac3 eac3 dca truehd mlp mp1float mp2float mp3float opus vorbis flac alac
  ape wavpack tta tak wmav1 wmav2 wmapro wmalossless wmavoice amrnb amrwb cook sipr ra_144 ra_288
  dsd_lsbf dsd_msbf dsd_lsbf_planar dsd_msbf_planar
  'pcm_*' adpcm_ms adpcm_ima_wav adpcm_ima_qt gsm_ms nellymoser speex
  subrip srt ass ssa webvtt movtext pgssub dvbsub dvdsub sami microdvd subviewer mpl2 text
)
SERVER_ENCODERS=(flac pcm_s16le webvtt subrip srt ass mjpeg png rawvideo wrapped_avframe)
SERVER_MUXERS=(hls mp4 mov mpegts matroska adts flac wav pcm_s16le webvtt srt ass image2 image2pipe mjpeg rawvideo null)
SERVER_FILTERS=(
  null anull copy acopy format aformat scale zscale tonemap setparams fps settb asettb setpts asetpts
  trim atrim select aselect overlay crop pad transpose hflip vflip yadif bwdif thumbnail
  color testsrc2 sine anullsrc aresample pan volume loudnorm hwupload hwdownload hwmap split asplit
)

SERVER_COMMON_FLAGS=(
  --disable-gpl --disable-nonfree --disable-version3
  --disable-autodetect --disable-everything
  --disable-doc --disable-debug --disable-ffplay --enable-ffmpeg --enable-ffprobe
  --enable-static --disable-shared --enable-pic
  # No network code at all: the server reads local files and serves clients itself,
  # so a crafted media file can never make FFmpeg open a connection.
  --disable-network
  --enable-protocol=file,pipe
  --enable-zlib --enable-libdav1d --enable-libzimg --enable-iconv
  --enable-parsers --enable-bsfs
  --enable-indev=lavfi
  "--enable-demuxer=$(join "${SERVER_DEMUXERS[@]}")"
  "--enable-decoder=$(join "${SERVER_DECODERS[@]}")"
  "--enable-encoder=$(join "${SERVER_ENCODERS[@]}")"
  "--enable-muxer=$(join "${SERVER_MUXERS[@]}")"
  "--enable-filter=$(join "${SERVER_FILTERS[@]}")"
)

# Pieces chosen per platform.
#
# H.264, HEVC and AAC on Windows and macOS are decoded and encoded by the operating
# system (Media Foundation, VideoToolbox, AudioToolbox) and never by code of our own.
# patches/ffmpeg.patch adds the decoders FFmpeg lacks for that. FFmpeg's
# own h264, hevc, aac and aac_latm must stay out there. FFmpeg builds them again as
# soon as one of their "hwaccel" add-ons is enabled, so those are named one by one;
# build.sh checks the result.
#
# H.264 encoding without a GPU:
#   Windows: Media Foundation's built-in software encoder (part of the OS)
#   macOS:   VideoToolbox (always present, software fallback inside the OS)
#   Linux:   OpenH264, shipped as a replaceable shared library
OTHER_CODECS=(av1 mpeg2 vc1 vp9 wmv3) # hardware decoding besides H.264 and HEVC
hwaccels() { local api c list=(); for api in "$@"; do for c in "${OTHER_CODECS[@]}"; do list+=("${c}_${api}"); done; done; join "${list[@]}"; }

SERVER_LINUX_FLAGS=(
  --enable-decoder=h264,hevc,aac,aac_latm --enable-encoder=aac
  --enable-vaapi --enable-libdrm --enable-libopenh264
  '--enable-hwaccel=*_vaapi,*_nvdec'
  --enable-encoder=libopenh264,h264_vaapi,hevc_vaapi
  --enable-filter=scale_vaapi,tonemap_vaapi,deinterlace_vaapi
)
SERVER_NVIDIA_FLAGS=(
  --enable-ffnvcodec --enable-nvenc --enable-nvdec
  --enable-encoder=h264_nvenc,hevc_nvenc
)
SERVER_QSV_FLAGS=(
  --enable-libvpl
  --enable-encoder=h264_qsv,hevc_qsv
  --enable-filter=scale_qsv,vpp_qsv
)
SERVER_WINDOWS_FLAGS=(
  --enable-d3d11va --enable-dxva2 --enable-mediafoundation --enable-amf
  --enable-decoder=h264_mf,hevc_mf,aac_mf
  "--enable-hwaccel=$(hwaccels d3d11va d3d11va2 dxva2 nvdec),mpeg1_nvdec,mpeg4_nvdec,vp8_nvdec,mjpeg_nvdec"
  --enable-encoder=h264_mf,hevc_mf,aac_mf,h264_amf,hevc_amf
)
SERVER_MACOS_FLAGS=(
  --enable-videotoolbox --enable-audiotoolbox
  --enable-decoder=h264_vt,hevc_vt,aac_at
  --enable-hwaccel=av1_videotoolbox,h263_videotoolbox,mpeg1_videotoolbox,mpeg2_videotoolbox,mpeg4_videotoolbox,prores_videotoolbox,vp9_videotoolbox
  --enable-encoder=h264_videotoolbox,hevc_videotoolbox,aac_at
  --enable-filter=scale_vt
)
