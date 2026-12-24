#!/usr/bin/env bash
# Builds and tests every target on one Apple silicon Mac.
#
#   server/build_all.sh [target...]     (default: all five)
#
# macOS targets build directly. Linux and Windows targets build in Ubuntu containers,
# so Docker must be running and able to start linux/amd64 containers (see README.md).
set -euo pipefail
SERVER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "${SERVER_DIR}")"
OUT="${HANBAM_SERVER_OUT:-${SERVER_DIR}/out}"
source "${SERVER_DIR}/versions.env"
[[ $# -gt 0 ]] || set -- macos-arm64 macos-x64 linux-arm64 linux-x64 windows-x64
[[ -z "$(git -C "${REPO}" status --porcelain)" ]] || { echo "Commit or remove local changes first: packages name the commit they were built from." >&2; exit 1; }
REVISION="$(git -C "${REPO}" rev-parse HEAD)"
mkdir -p "${OUT}"

in_container() { # platform, image, script
  docker run --rm --platform "$1" -v "${REPO}:/repo:ro" -v "${OUT}:/out" \
    -e HANBAM_SERVER_OUT=/out -e "HANBAM_SERVER_REVISION=${REVISION}" -e WINEDEBUG=-all "$2" bash -euc "$3"
}

for target in "$@"; do
  package="hanbam-server-ffmpeg-${SERVER_FFMPEG_VERSION}-${target}"
  archive="${package}.tar.gz"; [[ "${target}" != windows-* ]] || archive="${package}.zip"
  rm -f "${OUT:?}/${archive}" "${OUT:?}/${archive}.verified"
  build="/repo/server/install_deps.sh ${target} >/dev/null && /repo/server/build.sh ${target}"
  verify="/repo/server/verify.sh /out/${package}"
  case "${target}" in
    macos-*)
      HANBAM_SERVER_OUT="${OUT}" HANBAM_SERVER_REVISION="${REVISION}" "${SERVER_DIR}/build.sh" "${target}"
      "${SERVER_DIR}/verify.sh" "${OUT}/${package}" "${SERVER_DIR}/samples" ;;
    # Ubuntu 22.04 sets the oldest supported glibc.
    linux-arm64) in_container linux/arm64 ubuntu:22.04 "${build} && ${verify} /repo/server/samples" ;;
    linux-x64) in_container linux/amd64 ubuntu:22.04 "${build} && ${verify} /repo/server/samples" ;;
    windows-x64)
      in_container linux/arm64 ubuntu:24.04 "${build}"
      # Wine has no Media Foundation encoder, so this covers everything except real transcoding.
      in_container linux/amd64 ubuntu:24.04 "apt-get update -qq && apt-get install -y -qq --no-install-recommends wine64 binutils >/dev/null
        export RUNNER=\$(command -v wine || command -v wine64 || echo /usr/lib/wine/wine64); ${verify}"
      echo "[NOTE] Run server/verify.sh with server/samples on a real Windows PC (Git Bash) before release." ;;
    *) echo "Unknown target ${target}" >&2; exit 1 ;;
  esac
  # release.sh publishes only archives that carry this mark of a passed test.
  (cd "${OUT}" && shasum -a 256 "${archive}" > "${archive}.verified")
done
echo "[OK] $*"
