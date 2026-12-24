#!/usr/bin/env bash
# Publishes the packages built by build_all.sh as GitHub release server-v<version>-<build number>.
# Needs a signed-in GitHub CLI.
#
#   server/release.sh <build number>
set -euo pipefail
SERVER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${HANBAM_SERVER_OUT:-${SERVER_DIR}/out}"
source "${SERVER_DIR}/versions.env"
[[ "${1:-}" =~ ^[0-9]+$ ]] || { echo "usage: server/release.sh <build number>" >&2; exit 1; }
TAG="server-v${SERVER_FFMPEG_VERSION}-$1"
REPO=fastutlego/hanbam-player-lib
die() { echo "[FAIL] $*" >&2; exit 1; }

cd "${SERVER_DIR}/.."
[[ -z "$(git status --porcelain)" ]] || die "Uncommitted changes"
git fetch -q origin develop
REVISION="$(git rev-parse HEAD)"
git merge-base --is-ancestor "${REVISION}" origin/develop || die "HEAD is not on develop"
TAGGED="$(git ls-remote origin "refs/tags/${TAG}" | cut -f1)"
# A tag left by an interrupted run of this script may be completed, but never moved.
[[ -z "${TAGGED}" || "${TAGGED}" == "${REVISION}" ]] || die "${TAG} already exists on another commit"
if gh release view "${TAG}" --repo "${REPO}" >/dev/null 2>&1; then die "${TAG} is already published"; fi

"${SERVER_DIR}/build.sh" sources
cd "${OUT}"
P="hanbam-server-ffmpeg-${SERVER_FFMPEG_VERSION}"
FILES=("${P}-macos-arm64.tar.gz" "${P}-macos-x64.tar.gz" "${P}-linux-arm64.tar.gz" "${P}-linux-x64.tar.gz" "${P}-windows-x64.zip")
for file in "${FILES[@]}"; do
  [[ -f "${file}" ]] || die "${file} is missing: run server/build_all.sh"
  shasum -a 256 -c "${file}.verified" >/dev/null 2>&1 || die "${file} has not passed its tests: run server/build_all.sh"
  dir="${file%.zip}"; dir="${dir%.tar.gz}"
  if [[ "${file}" == *.zip ]]; then info="$(unzip -p "${file}" "${dir}/BUILD_INFO.txt")"; else info="$(tar -xOf "${file}" "${dir}/BUILD_INFO.txt")"; fi
  grep -q "/tree/${REVISION}/" <<<"${info}" || die "${file} was not built from ${REVISION}"
done
FILES+=("${P}-source.tar.xz")
# The builder's account name must not reach a published file.
for file in "${FILES[@]}"; do
  [[ "${file}" == *.tar.* ]] || continue
  listing="$(tar -tvf "${file}")"
  if grep -qw -- "$(id -un)" <<<"${listing}"; then die "${file} contains the account name"; fi
done
shasum -a 256 "${FILES[@]}" > SHA256SUMS.txt; cat SHA256SUMS.txt

[[ -n "${TAGGED}" ]] || git -C "${SERVER_DIR}" push origin "${REVISION}:refs/tags/${TAG}"
# Not marked "latest": that label stays with the mobile library releases.
gh release create "${TAG}" "${FILES[@]}" SHA256SUMS.txt --repo "${REPO}" --verify-tag --latest=false \
  --title "Media server FFmpeg executables ${TAG}" \
  --notes "LGPL-2.1-or-later ffmpeg and ffprobe for Windows, macOS and Linux, with corresponding source. See server/README.md."
