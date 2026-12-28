#!/usr/bin/env bash
# Builds LGPL-only ffmpeg/ffprobe executables for the media server.
#
#   server/build.sh linux-x64 | linux-arm64 | windows-x64 | macos-arm64 | macos-x64
#   server/build.sh sources          (corresponding-source archive only)
#
# Linux and Windows targets build on Ubuntu (see server/install_deps.sh);
# macOS targets build on an Apple silicon Mac. server/build_all.sh runs every target
# on one Mac. All sources come from server/third_party; nothing is downloaded. Output goes to
# ${HANBAM_SERVER_OUT:-server/out}, scratch files to ${HANBAM_SERVER_WORK}.
set -euo pipefail

SERVER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SERVER_DIR}/versions.env"
source "${SERVER_DIR}/configure_flags.sh"

usage() { sed -n '4,5p' "${BASH_SOURCE[0]}" >&2; exit 1; }
TARGET="${1:-}"
case "${TARGET}" in linux-x64|linux-arm64|windows-x64|macos-arm64|macos-x64|sources) ;; *) usage ;; esac

WORK="${HANBAM_SERVER_WORK:-/tmp/hanbam-server-ffmpeg}"
OUT="${HANBAM_SERVER_OUT:-${SERVER_DIR}/out}"
SRC="${WORK}/src"
BUILD="${WORK}/build-${TARGET}"
PREFIX="${WORK}/deps-${TARGET}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu)"
mkdir -p "${SRC}" "${OUT}"

log() { echo; echo "==> $*"; }
die() { echo "[FAIL] $*" >&2; exit 1; }
logged() { # log file, command...: quiet unless the command fails
  local file="$1"; shift
  "$@" >"${file}" 2>&1 || { tail -40 "${file}" >&2; die "$1 failed, see ${file}"; }
}

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

fetch() { # unpack the committed archive of the named source into ${SRC}/<name>, apply patches/<name>.patch
  local archive="${SERVER_DIR}/third_party/$1.tar.xz" expected
  expected="$(awk -v f="$1.tar.xz" '$2 == f {print $1}' "${SERVER_DIR}/third_party/SHA256SUMS")"
  [[ -n "${expected}" ]] || die "Unknown source $1"
  local patch="${SERVER_DIR}/patches/$1.patch" stamp="${expected}"
  [[ ! -f "${patch}" ]] || stamp+=" $(sha256 "${patch}")"
  [[ "$(cat "${SRC}/$1.sha256" 2>/dev/null || true)" == "${stamp}" && -d "${SRC}/$1" ]] && return 0
  [[ "$(sha256 "${archive}")" == "${expected}" ]] || die "$1: archive hash mismatch"
  log "Unpacking $1"
  rm -rf "${SRC:?}/${1:?}"
  tar -xf "${archive}" -C "${SRC}"
  [[ ! -f "${patch}" ]] || patch -s -p1 -d "${SRC}/$1" <"${patch}" || die "$1: patch does not apply"
  echo "${stamp}" > "${SRC}/$1.sha256"
}

pack() { # archive.tar.<gz|xz>, parent directory, name: without the builder's user name or file attributes
  local owner=(--owner=0 --group=0 --numeric-owner)
  [[ "$(tar --version)" != *bsdtar* ]] || owner=(--uid 0 --gid 0 --uname "" --gname "" --no-xattrs --no-mac-metadata)
  tar -C "$2" "${owner[@]}" -caf "$1" "$3"
}

if [[ "${TARGET}" == "sources" ]]; then
  # This directory holds every source archive, so the corresponding source is the directory itself.
  bundle="hanbam-server-ffmpeg-${SERVER_FFMPEG_VERSION}-source"
  rm -rf "${WORK:?}/${bundle:?}"; mkdir -p "${WORK}/${bundle}"
  git -C "${SERVER_DIR}" archive --prefix=server/ HEAD . | tar -xf - -C "${WORK}/${bundle}"
  cp "${SERVER_DIR}/../LICENSE" "${WORK}/${bundle}/"
  pack "${OUT}/${bundle}.tar.xz" "${WORK}" "${bundle}"
  echo "[OK] ${OUT}/${bundle}.tar.xz"
  exit 0
fi

CC=gcc CXX=g++ AR=ar RANLIB=ranlib STRIP=strip HOST="" EXE="" ARCH_FLAG="" LDHARDEN=""
MESON_CROSS=() CMAKE_CROSS=()
HARDEN="-fPIC -fstack-protector-strong -D_FORTIFY_SOURCE=2 -ffile-prefix-map=${WORK}=/build"
case "${TARGET}" in
  linux-*)
    machine=x86_64; [[ "${TARGET}" == linux-arm64 ]] && machine=aarch64
    [[ "$(uname -s)-$(uname -m)" == "Linux-${machine}" ]] || die "${TARGET} must be built on Linux ${machine}"
    LDHARDEN="-static-libgcc -Wl,-z,relro,-z,now,-z,noexecstack"
    ;;
  windows-x64)
    HOST=x86_64-w64-mingw32 EXE=.exe
    CC=${HOST}-gcc CXX=${HOST}-g++ AR=${HOST}-ar RANLIB=${HOST}-ranlib STRIP=${HOST}-strip
    LDHARDEN="-static -Wl,--nxcompat,--dynamicbase,--high-entropy-va"
    ;;
  macos-*)
    [[ "$(uname -s)" == Darwin ]] || die "${TARGET} must be built on macOS"
    machine=arm64; [[ "${TARGET}" == macos-x64 ]] && machine=x86_64
    ARCH_FLAG="-arch ${machine} -mmacosx-version-min=12.0"
    CC=clang CXX=clang++ HOST="${machine}-apple-darwin"
    ;;
esac
CFLAGS_ALL="${HARDEN} ${ARCH_FLAG}" # each build system adds its own -O level
LDFLAGS_ALL="${LDHARDEN} ${ARCH_FLAG}"

rm -rf "${WORK:?}/build-${TARGET:?}" "${WORK:?}/deps-${TARGET:?}"
mkdir -p "${BUILD}" "${PREFIX}/lib/pkgconfig" "${PREFIX}/include"

if [[ "${TARGET}" != linux-* ]]; then
  system=windows cpu=x86_64 cmake_system=Windows
  if [[ "${TARGET}" == macos-* ]]; then
    system=darwin cmake_system=Darwin
    [[ "${TARGET}" == macos-arm64 ]] && cpu=aarch64
    CMAKE_CROSS+=("-DCMAKE_OSX_ARCHITECTURES=${machine}" -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0)
  fi
  cat > "${BUILD}/cross.ini" <<INI
[binaries]
c = '${CC}'
cpp = '${CXX}'
ar = '${AR}'
strip = '${STRIP}'
pkg-config = 'pkg-config'
[host_machine]
system = '${system}'
cpu_family = '${cpu}'
cpu = '${cpu}'
endian = 'little'
INI
  MESON_CROSS=(--cross-file "${BUILD}/cross.ini")
  CMAKE_CROSS+=("-DCMAKE_SYSTEM_NAME=${cmake_system}")
fi
# From here on only our own prefix may satisfy pkg-config.
export PKG_CONFIG_LIBDIR="${PREFIX}/lib/pkgconfig"

meson_dep() { # name, extra meson args...
  local name="$1"; shift
  log "Building ${name}"
  logged "${BUILD}/${name}-setup.log" meson setup "${BUILD}/${name}" "${SRC}/${name}" \
    --prefix="${PREFIX}" --libdir=lib --buildtype=release \
    "-Dc_args=${CFLAGS_ALL}" "-Dc_link_args=${LDFLAGS_ALL}" ${MESON_CROSS[@]+"${MESON_CROSS[@]}"} "$@"
  logged "${BUILD}/${name}.log" ninja -C "${BUILD}/${name}" -j "${JOBS}" install
}
cmake_dep() { # name, extra cmake args...
  local name="$1"; shift
  log "Building ${name}"
  logged "${BUILD}/${name}-setup.log" cmake -S "${SRC}/${name}" -B "${BUILD}/${name}" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="${PREFIX}" -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_C_COMPILER="${CC}" -DCMAKE_CXX_COMPILER="${CXX}" -DCMAKE_C_FLAGS="${HARDEN}" -DCMAKE_CXX_FLAGS="${HARDEN}" \
    ${CMAKE_CROSS[@]+"${CMAKE_CROSS[@]}"} "$@"
  logged "${BUILD}/${name}.log" cmake --build "${BUILD}/${name}" -j "${JOBS}" --target install
}

# --- dependencies -----------------------------------------------------------
fetch ffmpeg

fetch zlib; log "Building zlib"
cp -R "${SRC}/zlib" "${BUILD}/zlib"
build_zlib() (
  cd "${BUILD}/zlib"
  if [[ "${TARGET}" == windows-x64 ]]; then
    make -f win32/Makefile.gcc PREFIX="${HOST}-" -j "${JOBS}" libz.a
    cp libz.a "${PREFIX}/lib/"; cp zlib.h zconf.h "${PREFIX}/include/"
  else
    CC="${CC}" CFLAGS="-O2 ${CFLAGS_ALL}" ./configure --static --prefix="${PREFIX}"
    make -j "${JOBS}" libz.a; make install
  fi
)
logged "${BUILD}/zlib.log" build_zlib

fetch dav1d
meson_dep dav1d --default-library=static -Denable_tools=false -Denable_tests=false

fetch zimg; log "Building zimg"
cp -R "${SRC}/zimg" "${BUILD}/zimg"
build_zimg() (
  cd "${BUILD}/zimg"
  ./autogen.sh
  ./configure ${HOST:+--host="${HOST}"} --prefix="${PREFIX}" --disable-shared --enable-static --with-pic \
    CC="${CC}" CXX="${CXX}" CFLAGS="-O2 ${CFLAGS_ALL}" CXXFLAGS="-O2 ${CFLAGS_ALL}" LDFLAGS="${ARCH_FLAG}"
  make -j "${JOBS}" install
)
logged "${BUILD}/zimg.log" build_zimg

FLAGS=("${SERVER_COMMON_FLAGS[@]}")
EXTRA_LIBS="-lm"
if [[ "${TARGET}" != macos-* ]]; then
  fetch nv-codec-headers
  logged "${BUILD}/nv-codec-headers.log" make -C "${SRC}/nv-codec-headers" PREFIX="${PREFIX}" install
  FLAGS+=("${SERVER_NVIDIA_FLAGS[@]}")
fi
if [[ "${TARGET}" == linux-* ]]; then
  fetch libdrm
  meson_dep libdrm --default-library=static -Dintel=disabled -Dradeon=disabled -Damdgpu=disabled -Dnouveau=disabled \
    -Dvmwgfx=disabled -Dcairo-tests=disabled -Dman-pages=disabled -Dvalgrind=disabled -Dtests=false -Dudev=false
  fetch libva
  # libva's meson file only offers shared libraries. Link it in instead, so the
  # executables also start on machines without libva.
  sed -i 's/= shared_library(/= library(/' "${SRC}/libva/va/meson.build"
  # Search the usual driver folders of the major distributions.
  multiarch="$(gcc -print-multiarch)"
  meson_dep libva --default-library=static --sysconfdir=/etc -Dwith_x11=no -Dwith_glx=no -Dwith_wayland=no \
    -Ddriverdir="/usr/lib/${multiarch}/dri:/usr/lib64/dri-nonfree:/usr/lib64/dri:/usr/lib/dri:/run/opengl-driver/lib/dri"
  fetch openh264; log "Building openh264"
  cp -R "${SRC}/openh264" "${BUILD}/openh264"
  logged "${BUILD}/openh264.log" make -C "${BUILD}/openh264" -j "${JOBS}" PREFIX="${PREFIX}" \
    CFLAGS_OPT="-O2 ${HARDEN}" LDFLAGS="-static-libstdc++ ${LDHARDEN}" install-shared
  FLAGS+=("${SERVER_LINUX_FLAGS[@]}")
  EXTRA_LIBS="-l:libstdc++.a -lm -ldl -lpthread"
fi
if [[ "${TARGET}" == linux-x64 || "${TARGET}" == windows-x64 ]]; then
  fetch libvpl
  cmake_dep libvpl -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=OFF -DINSTALL_EXAMPLES=OFF \
    -DMFX_MODULES_DIR=/usr/lib/x86_64-linux-gnu
  FLAGS+=("${SERVER_QSV_FLAGS[@]}")
fi
if [[ "${TARGET}" == windows-x64 ]]; then
  fetch amf; mkdir -p "${PREFIX}/include/AMF"
  cp -R "${SRC}/amf/amf/public/include/." "${PREFIX}/include/AMF/"
  fetch win-iconv
  cmake_dep win-iconv -DBUILD_SHARED=OFF -DBUILD_STATIC=ON -DBUILD_EXECUTABLE=OFF -DBUILD_TEST=OFF
  FLAGS+=("${SERVER_WINDOWS_FLAGS[@]}" --enable-w32threads
    --enable-cross-compile --arch=x86_64 --target-os=mingw32 "--cross-prefix=${HOST}-")
  EXTRA_LIBS="-liconv -lstdc++"
fi
if [[ "${TARGET}" == macos-* ]]; then
  FLAGS+=("${SERVER_MACOS_FLAGS[@]}" --enable-cross-compile --cc=clang "--arch=${machine}" --target-os=darwin)
  EXTRA_LIBS="-liconv -lc++"
fi

# --- FFmpeg -----------------------------------------------------------------
log "Building FFmpeg ${SERVER_FFMPEG_VERSION} for ${TARGET}"
mkdir -p "${BUILD}/ffmpeg"; cd "${BUILD}/ffmpeg"
LDEXE=""; [[ "${TARGET}" == linux-* ]] && LDEXE="-pie"
# FFmpeg's version script would otherwise ask git, which knows nothing about unpacked sources.
IFS='|' read -r _ _ _ ffmpeg_commit _ <<<"${SERVER_SOURCES[0]}"
if ! "${SRC}/ffmpeg/configure" --prefix=/ffmpeg --extra-version=hanbam-server \
  --pkg-config=pkg-config --pkg-config-flags=--static \
  --extra-cflags="-I${PREFIX}/include ${CFLAGS_ALL}" --extra-ldflags="-L${PREFIX}/lib ${LDFLAGS_ALL}" \
  --extra-ldexeflags="${LDEXE}" --extra-libs="${EXTRA_LIBS}" "${FLAGS[@]}" >configure.log 2>&1; then
  tail -30 ffbuild/config.log >&2; tail -10 configure.log >&2; die "FFmpeg configure failed"
fi
grep -E 'WARNING|did not match|^License' configure.log || true
grep -Eq '#define CONFIG_(GPL|NONFREE|VERSION3|GPLV3) 1' config.h && die "GPL/nonfree enabled"
if [[ "${TARGET}" != linux-* ]]; then
  # These belong to the operating system here, see configure_flags.sh.
  grep -E '#define CONFIG_((H264|HEVC|AAC|AAC_LATM|AAC_FIXED)_DECODER|AAC_ENCODER) 1' config_components.h \
    && die "FFmpeg's own H.264, HEVC or AAC codec enabled"
fi
# FFmpeg prints its configure line, so keep the build machine's paths out of it.
sed -i.bak -e "/^#define FFMPEG_CONFIGURATION/s#${PREFIX}#/deps#g" \
  -e "/^#define FFMPEG_CONFIGURATION/s#${WORK}#/build#g" config.h
make -j "${JOBS}" "REVISION=${SERVER_FFMPEG_VERSION}-${ffmpeg_commit:0:7}" "ffmpeg${EXE}" "ffprobe${EXE}" >make.log 2>&1 \
  || { grep -E "error:|[Uu]ndefined|referenced from" make.log | head -30 >&2; tail -15 make.log >&2; die "FFmpeg build failed"; }

# --- package ----------------------------------------------------------------
REVISION="${HANBAM_SERVER_REVISION:-$(git -c safe.directory='*' -C "${SERVER_DIR}" rev-parse HEAD 2>/dev/null || echo develop)}"
NAME="hanbam-server-ffmpeg-${SERVER_FFMPEG_VERSION}-${TARGET}"
STAGE="${BUILD}/${NAME}"
mkdir -p "${STAGE}/licenses"
for bin in ffmpeg ffprobe; do cp "${bin}${EXE}" "${STAGE}/"; "${STRIP}" "${STAGE}/${bin}${EXE}"; done
if [[ "${TARGET}" == linux-* ]]; then
  mkdir -p "${STAGE}/lib"
  cp -L "${PREFIX}/lib/libopenh264.so.8" "${STAGE}/lib/"; strip "${STAGE}/lib/libopenh264.so.8"
  for bin in ffmpeg ffprobe; do patchelf --set-rpath '$ORIGIN/lib' "${STAGE}/${bin}"; done
elif [[ "${TARGET}" == windows-x64 ]]; then
  # The mingw-w64 C runtime is linked in; its notices must travel with the executables.
  cp /usr/share/doc/mingw-w64-common/copyright "${STAGE}/licenses/mingw-w64-runtime.txt"
elif [[ "${TARGET}" == macos-* ]]; then
  # Ad-hoc signature only. The server app re-signs these with its Developer ID when packaging.
  for bin in ffmpeg ffprobe; do codesign --force --sign - "${STAGE}/${bin}"; done
fi

{
  echo "Hanbam media server FFmpeg executables: ${TARGET}"
  echo "License: LGPL-2.1-or-later (no GPL or nonfree component)"
  echo "Build scripts and all sources: https://github.com/fastutlego/hanbam-player-lib/tree/${REVISION}/server"
  echo "Complete source archive: hanbam-server-ffmpeg-${SERVER_FFMPEG_VERSION}-source.tar.xz in the same release"
  echo "This software is based in part on the work of the Independent JPEG Group."
  echo; echo "Components compiled in:"
} > "${STAGE}/BUILD_INFO.txt"
for entry in "${SERVER_SOURCES[@]}"; do
  IFS='|' read -r name url version pin license <<<"${entry}"
  case "${name}:${TARGET}" in
    openh264:linux-*|libva:linux-*|libdrm:linux-*|win-iconv:windows-*|amf:windows-*) ;;
    libvpl:linux-x64|libvpl:windows-*|nv-codec-headers:linux-*|nv-codec-headers:windows-*) ;;
    openh264:*|libva:*|libdrm:*|win-iconv:*|amf:*|libvpl:*|nv-codec-headers:*) continue ;;
  esac
  echo "  ${name} ${version} (${pin}) ${license}" >> "${STAGE}/BUILD_INFO.txt"
  case "${name}" in
    ffmpeg)
      cp "${SRC}/ffmpeg/COPYING.LGPLv2.1" "${STAGE}/licenses/ffmpeg.txt"
      {
        echo "This software is based in part on the work of the Independent JPEG Group."
        echo "FFmpeg's jfdctfst.c, jfdctint_template.c and jrevdct.c derive from libjpeg and were"
        echo "adapted by the FFmpeg project (naming, types, bit depth templates, extra transform sizes)."
        echo "The exact files are in the source archive under ffmpeg/libavcodec/."
        echo; cat "${SRC}/ffmpeg/LICENSE.md"
      } > "${STAGE}/licenses/ffmpeg-notices.txt" ;;
    libdrm) awk '{print} /\*\// && ++n == 2 {exit}' "${SRC}/libdrm/xf86drm.c" > "${STAGE}/licenses/libdrm.txt" ;;
    nv-codec-headers) sed -n '1,/\*\//p' "${SRC}/${name}/include/ffnvcodec/nvEncodeAPI.h" > "${STAGE}/licenses/${name}.txt" ;;
    win-iconv) echo "win-iconv is placed in the public domain by its author." > "${STAGE}/licenses/${name}.txt" ;;
    *)
      found=""
      for file in COPYING LICENSE LICENSE.txt; do
        [[ -f "${SRC}/${name}/${file}" ]] && { found="${file}"; break; }
      done
      [[ -n "${found}" ]] || die "No license file found for ${name}"
      cp "${SRC}/${name}/${found}" "${STAGE}/licenses/${name}.txt" ;;
  esac
done
{ echo; echo "FFmpeg configure line:"; grep '^#define FFMPEG_CONFIGURATION' config.h | cut -d' ' -f3-; } >> "${STAGE}/BUILD_INFO.txt"

rm -rf "${OUT:?}/${NAME:?}"
cp -R "${STAGE}" "${OUT}/${NAME}"
if [[ "${TARGET}" == windows-x64 ]]; then
  archive="${NAME}.zip"; rm -f "${OUT:?}/${archive:?}"; (cd "${BUILD}" && zip -qrX "${OUT}/${archive}" "${NAME}")
else
  archive="${NAME}.tar.gz"; pack "${OUT}/${archive}" "${BUILD}" "${NAME}"
fi
echo "[OK] ${OUT}/${archive}"
