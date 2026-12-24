#!/usr/bin/env bash
set -euo pipefail

# Reproducibly cross-builds hardened, path-sanitized LGPL v2.1 dynamic FFmpeg 7.1.1
# shared libraries (libavutil, libswresample, libswscale, libavcodec, libavformat)
# + HanbamBridge for macOS host (arm64), iOS (.xcframework), and Android (arm64-v8a, x86_64).
#
# Uses bare toolchain names on PATH, fixed --prefix=/lgpl-out with DESTDIR staging,
# and -ffile-prefix-map so no developer host paths enter compiled binaries.

BRIDGE_ONLY=0
for arg in "$@"; do
  case "${arg}" in
    --bridge-only) BRIDGE_ONLY=1 ;;
    *) echo "Unknown argument: ${arg}" >&2; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/FFMPEG_UPSTREAM.env"
source "${SCRIPT_DIR}/configure_flags.sh"

SCRATCH_ROOT="${HANBAM_LGPL_SCRATCH:-/tmp/hanbam-player-lib-build}"
OUT_ROOT="${HANBAM_LGPL_OUT:-${SCRATCH_ROOT}/out}"
SRC_DIR="${SCRATCH_ROOT}/ffmpeg-${FFMPEG_VERSION}"
TARBALL="${SCRATCH_ROOT}/${FFMPEG_TARBALL_FILENAME}"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || nproc || echo 4)"

if [[ -z "${ANDROID_HOME:-}" ]]; then
  if [[ -d "${HOME}/Library/Android/sdk" ]]; then
    export ANDROID_HOME="${HOME}/Library/Android/sdk"
  else
    export ANDROID_HOME="/opt/android-sdk"
  fi
fi
NDK_DIR="${ANDROID_NDK_HOME:-${ANDROID_HOME}/ndk/${ANDROID_NDK_VERSION:-28.2.13676358}}"
NDK_LLVM_BIN="${NDK_DIR}/toolchains/llvm/prebuilt/darwin-x86_64/bin"
JAVA_HOME_DIR="${JAVA_HOME:-$(/usr/libexec/java_home 2>/dev/null || true)}"

PREFIX_MAP_FLAGS="-ffile-prefix-map=${SCRATCH_ROOT}=/src -ffile-prefix-map=${SCRIPT_DIR}=/lib -ffile-prefix-map=${HOME}=/builder"

mkdir -p "${SCRATCH_ROOT}" \
  "${OUT_ROOT}/macos-arm64" \
  "${OUT_ROOT}/ios/Frameworks" \
  "${OUT_ROOT}/android/jniLibs/arm64-v8a" \
  "${OUT_ROOT}/android/jniLibs/x86_64"

fetch_and_verify_source() {
  if [[ ! -f "${TARBALL}" ]]; then
    if [[ -f "/tmp/hanbam-native-build/ffmpeg/${FFMPEG_TARBALL_FILENAME}" ]]; then
      cp "/tmp/hanbam-native-build/ffmpeg/${FFMPEG_TARBALL_FILENAME}" "${TARBALL}"
    else
      curl -fL --retry 3 "${FFMPEG_TARBALL_UPSTREAM_URL}" -o "${TARBALL}" \
        || curl -fL --retry 3 "${FFMPEG_TARBALL_MIRROR_URL}" -o "${TARBALL}"
    fi
  fi
  local actual_sha
  actual_sha="$(shasum -a 256 "${TARBALL}" | awk '{print $1}')"
  [[ "${actual_sha}" == "${FFMPEG_TARBALL_SHA256}" ]] || { echo "[FAIL] Source tarball SHA-256 mismatch" >&2; exit 1; }
  if [[ ! -d "${SRC_DIR}" ]]; then
    tar -xf "${TARBALL}" -C "${SCRATCH_ROOT}"
  fi
}

verify_no_gpl_in_config() {
  local cfg_h="$1/config.h"
  [[ -f "${cfg_h}" ]] || { echo "[FAIL] Missing ${cfg_h}" >&2; exit 1; }
  if grep -Eq '#define CONFIG_(GPL|NONFREE) 1' "${cfg_h}"; then
    echo "[FAIL] GPL/nonfree enabled" >&2
    exit 1
  fi
  for dec in H264 HEVC VVC AAC AAC_FIXED AAC_LATM TRUEHD MLP DCA; do
    if grep -Eq "#define CONFIG_${dec}_DECODER 1" "${cfg_h}"; then
      echo "[FAIL] Forbidden decoder ${dec}" >&2
      exit 1
    fi
  done
  echo "[PASS] Verified LGPL v2.1 config.h in $1"
}

build_macos_host() {
  local build_dir="${SCRATCH_ROOT}/build-macos-arm64"
  local destdir="${SCRATCH_ROOT}/stage/macos-arm64"
  local prefix="${destdir}/lgpl-out"
  if [[ "${BRIDGE_ONLY}" -eq 0 || ! -f "${OUT_ROOT}/macos-arm64/libavcodec.dylib" || ! -f "${prefix}/include/libavformat/avformat.h" ]]; then
    rm -rf "${build_dir}" "${destdir}"
    mkdir -p "${build_dir}" "${destdir}"
    (
      cd "${build_dir}"
      "${SRC_DIR}/configure" "${FFMPEG_LGPL_FLAGS[@]}" --prefix="/lgpl-out" --arch=arm64 \
        --cc="xcrun --sdk macosx clang" \
        --extra-cflags="-arch arm64 -mmacosx-version-min=14.0 -O3 -fPIC -fstack-protector-strong" \
        --extra-ldflags="-arch arm64 -mmacosx-version-min=14.0" \
        --install-name-dir="@loader_path"
      verify_no_gpl_in_config "${build_dir}"
      make -j"${JOBS}" && make DESTDIR="${destdir}" install
    )
    for lib in "${FFMPEG_CANONICAL_LIBS[@]}"; do
      cp "$(readlink -f "${prefix}/lib/${lib}.dylib")" "${OUT_ROOT}/macos-arm64/${lib}.dylib"
      install_name_tool -id "@loader_path/${lib}.dylib" "${OUT_ROOT}/macos-arm64/${lib}.dylib"
    done
    for lib in "${FFMPEG_CANONICAL_LIBS[@]}"; do
      local target="${OUT_ROOT}/macos-arm64/${lib}.dylib"
      while IFS= read -r dep; do
        for canon in "${FFMPEG_CANONICAL_LIBS[@]}"; do
          [[ "${dep}" == *"/${canon}."*.dylib ]] && install_name_tool -change "${dep}" "@loader_path/${canon}.dylib" "${target}"
        done
      done < <(otool -L "${target}" | tail -n +2 | awk '{print $1}')
      strip -x "${target}" || true
    done
  fi
  local jni_flags=() jni_src=()
  if [[ -n "${JAVA_HOME_DIR}" && -f "${JAVA_HOME_DIR}/include/jni.h" ]]; then
    jni_flags+=("-I${JAVA_HOME_DIR}/include" "-I${JAVA_HOME_DIR}/include/darwin")
    jni_src+=("${SCRIPT_DIR}/native/src/hanbam_ffmpeg_jni.c")
  fi
  xcrun --sdk macosx clang -std=c11 -dynamiclib -fPIC -O2 -Wall -Wextra -Werror \
    -fstack-protector-strong ${PREFIX_MAP_FLAGS} \
    -DHANBAM_WITH_FFMPEG -mmacosx-version-min=14.0 \
    -I"${SCRIPT_DIR}/native/include" -I"${prefix}/include" "${jni_flags[@]}" \
    "${SCRIPT_DIR}/native/src/hanbam_ffmpeg_bridge.c" "${jni_src[@]}" \
    -L"${OUT_ROOT}/macos-arm64" -lavformat -lavcodec -lswresample -lswscale -lavutil -lm \
    -Wl,-install_name,@loader_path/libhanbam_bridge.dylib -Wl,-rpath,@loader_path \
    -o "${OUT_ROOT}/macos-arm64/libhanbam_bridge.dylib"
  strip -x "${OUT_ROOT}/macos-arm64/libhanbam_bridge.dylib" || true
}

package_ios_fw() {
  local bin_src="$1" fw_name="$2" fw_dir="$3" platform_name="$4"
  rm -rf "${fw_dir}" && mkdir -p "${fw_dir}"
  cp "${bin_src}" "${fw_dir}/${fw_name}"
  install_name_tool -id "@rpath/${fw_name}.framework/${fw_name}" "${fw_dir}/${fw_name}"
  while IFS= read -r dep; do
    for canon in "${FFMPEG_CANONICAL_LIBS[@]}"; do
      if [[ "${dep}" == *"/${canon}."*.dylib || "${dep}" == *"/${canon}.dylib" ]]; then
        install_name_tool -change "${dep}" "@rpath/${canon}.framework/${canon}" "${fw_dir}/${fw_name}"
      fi
    done
  done < <(otool -L "${fw_dir}/${fw_name}" | tail -n +2 | awk '{print $1}')
  strip -x "${fw_dir}/${fw_name}" || true
  cat > "${fw_dir}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>${fw_name}</string>
  <key>CFBundleIdentifier</key><string>com.fastutle.hanbamplayer.ffmpeg.${fw_name}</string>
  <key>CFBundleName</key><string>${fw_name}</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>${FFMPEG_VERSION}</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>CFBundleSupportedPlatforms</key><array><string>${platform_name}</string></array>
  <key>MinimumOSVersion</key><string>17.0</string>
</dict></plist>
PLIST
}

build_ios_slice() {
  local slice_name="$1" sdk_name="$2" min_flag="$3" platform_name="$4"
  local sdk_path
  sdk_path="$(xcrun --sdk "${sdk_name}" --show-sdk-path)"
  local build_dir="${SCRATCH_ROOT}/build-${slice_name}"
  local destdir="${SCRATCH_ROOT}/stage/${slice_name}"
  local prefix="${destdir}/lgpl-out"
  local fw_root="${SCRATCH_ROOT}/frameworks/${slice_name}"
  if [[ "${BRIDGE_ONLY}" -eq 0 || ! -f "${prefix}/lib/libavcodec.dylib" || ! -f "${prefix}/include/libavformat/avformat.h" ]]; then
    rm -rf "${build_dir}" "${destdir}" "${fw_root}" && mkdir -p "${build_dir}" "${destdir}" "${fw_root}"
    (
      cd "${build_dir}"
      "${SRC_DIR}/configure" "${FFMPEG_LGPL_FLAGS[@]}" --prefix="/lgpl-out" \
        --enable-cross-compile --target-os=darwin --arch=arm64 --sysroot="${sdk_path}" \
        --cc="xcrun --sdk ${sdk_name} clang" --as="xcrun --sdk ${sdk_name} clang" \
        --ar="xcrun --sdk ${sdk_name} ar" --ranlib="xcrun --sdk ${sdk_name} ranlib" --strip="xcrun --sdk ${sdk_name} strip" \
        --extra-cflags="-arch arm64 ${min_flag} -O3 -fPIC -fstack-protector-strong" \
        --extra-ldflags="-arch arm64 ${min_flag}" \
        --install-name-dir="@rpath"
      verify_no_gpl_in_config "${build_dir}"
      make -j"${JOBS}" && make DESTDIR="${destdir}" install
    )
    for lib in "${FFMPEG_CANONICAL_LIBS[@]}"; do
      package_ios_fw "$(readlink -f "${prefix}/lib/${lib}.dylib")" "${lib}" "${fw_root}/${lib}.framework" "${platform_name}"
    done
  fi
  mkdir -p "${fw_root}"
  xcrun --sdk "${sdk_name}" clang -std=c11 -dynamiclib -fPIC -O2 -Wall -Wextra -Werror \
    -fstack-protector-strong ${PREFIX_MAP_FLAGS} \
    -DHANBAM_WITH_FFMPEG -arch arm64 ${min_flag} -isysroot "${sdk_path}" \
    -I"${SCRIPT_DIR}/native/include" -I"${prefix}/include" \
    "${SCRIPT_DIR}/native/src/hanbam_ffmpeg_bridge.c" \
    -L"${prefix}/lib" -lavformat -lavcodec -lswresample -lswscale -lavutil -lm \
    -Wl,-install_name,@rpath/HanbamBridge.framework/HanbamBridge -o "${prefix}/lib/libhanbam_bridge.dylib"
  package_ios_fw "${prefix}/lib/libhanbam_bridge.dylib" "HanbamBridge" "${fw_root}/HanbamBridge.framework" "${platform_name}"
}

build_android_abi() {
  local abi="$1" arch="$2" cpu="$3" triple="$4"
  shift 4
  local extra_cfg=("$@")
  local build_dir="${SCRATCH_ROOT}/build-android-${abi}"
  local destdir="${SCRATCH_ROOT}/stage/android-${abi}"
  local prefix="${destdir}/lgpl-out"
  local out_dir="${OUT_ROOT}/android/jniLibs/${abi}"
  mkdir -p "${out_dir}"
  if [[ "${BRIDGE_ONLY}" -eq 0 || ! -f "${out_dir}/libavcodec.so" || ! -f "${prefix}/include/libavformat/avformat.h" ]]; then
    rm -rf "${build_dir}" "${destdir}" && mkdir -p "${build_dir}" "${destdir}" "${out_dir}"
    (
      export PATH="${NDK_LLVM_BIN}:${PATH}"
      cd "${build_dir}"
      "${SRC_DIR}/configure" "${FFMPEG_LGPL_FLAGS[@]}" --prefix="/lgpl-out" \
        --enable-cross-compile --target-os=android --arch="${arch}" --cpu="${cpu}" \
        --cc="${triple}26-clang" --cxx="${triple}26-clang++" \
        --ar="llvm-ar" --nm="llvm-nm" --ranlib="llvm-ranlib" --strip="llvm-strip" \
        --extra-cflags="-O3 -fPIC -fstack-protector-strong -D_FORTIFY_SOURCE=2" \
        --extra-ldflags="-Wl,-z,relro,-z,now,-z,noexecstack,-z,max-page-size=16384" \
        ${extra_cfg[@]+"${extra_cfg[@]}"}
      verify_no_gpl_in_config "${build_dir}"
      make -j"${JOBS}" && make DESTDIR="${destdir}" install
    )
    for lib in "${FFMPEG_CANONICAL_LIBS[@]}"; do
      cp "$(readlink -f "${prefix}/lib/${lib}.so")" "${out_dir}/${lib}.so"
      "${NDK_LLVM_BIN}/llvm-strip" --strip-unneeded "${out_dir}/${lib}.so"
    done
  fi
  (
    export PATH="${NDK_LLVM_BIN}:${PATH}"
    "${triple}26-clang" -std=c11 -shared -fPIC -O2 -Wall -Wextra -Werror \
      -fstack-protector-strong -D_FORTIFY_SOURCE=2 ${PREFIX_MAP_FLAGS} \
      -DHANBAM_WITH_FFMPEG -I"${SCRIPT_DIR}/native/include" -I"${prefix}/include" \
      "${SCRIPT_DIR}/native/src/hanbam_ffmpeg_bridge.c" "${SCRIPT_DIR}/native/src/hanbam_ffmpeg_jni.c" \
      -L"${out_dir}" -lavformat -lavcodec -lswresample -lswscale -lavutil -lm \
      -Wl,-soname,libhanbam_bridge.so -Wl,-z,relro,-z,now,-z,noexecstack,-z,max-page-size=16384 \
      -o "${out_dir}/libhanbam_bridge.so"
    llvm-strip --strip-unneeded "${out_dir}/libhanbam_bridge.so"
  )
  for lib in "${FFMPEG_CANONICAL_LIBS[@]}" "libhanbam_bridge"; do
    local soname
    soname="$("${NDK_LLVM_BIN}/llvm-readobj" --dynamic-table "${out_dir}/${lib}.so" | awk '/SONAME/{print $NF}' | tr -d '[]')"
    [[ "${soname}" == "${lib}.so" ]] || { echo "[FAIL] Bad SONAME for ${abi}/${lib}.so: ${soname}" >&2; exit 1; }
  done
}

TARGETS="${TARGETS:-all}"
fetch_and_verify_source
[[ "${TARGETS}" == "all" || "${TARGETS}" == *"macos"* ]] && build_macos_host
if [[ "${TARGETS}" == "all" || "${TARGETS}" == *"ios"* ]]; then
  build_ios_slice "ios-arm64" "iphoneos" "-mios-version-min=17.0" "iPhoneOS"
  build_ios_slice "ios-arm64-sim" "iphonesimulator" "-mios-simulator-version-min=17.0" "iPhoneSimulator"
  for fw in "${FFMPEG_CANONICAL_LIBS[@]}" "HanbamBridge"; do
    rm -rf "${OUT_ROOT}/ios/Frameworks/${fw}.xcframework"
    xcodebuild -create-xcframework \
      -framework "${SCRATCH_ROOT}/frameworks/ios-arm64/${fw}.framework" \
      -framework "${SCRATCH_ROOT}/frameworks/ios-arm64-sim/${fw}.framework" \
      -output "${OUT_ROOT}/ios/Frameworks/${fw}.xcframework"
  done
fi
if [[ "${TARGETS}" == "all" || "${TARGETS}" == *"android"* ]]; then
  build_android_abi "arm64-v8a" "aarch64" "armv8-a" "aarch64-linux-android"
  build_android_abi "x86_64" "x86_64" "x86-64" "x86_64-linux-android" --disable-x86asm
fi
echo "[OK] Built hardened, path-sanitized LGPL v2.1 FFmpeg ${FFMPEG_VERSION} + HanbamBridge into ${OUT_ROOT}"
