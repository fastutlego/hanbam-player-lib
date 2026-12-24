#!/usr/bin/env bash
# Maintainer tool: downloads the sources pinned in versions.env and rewrites third_party/.
# Needs Linux (GNU tar) and network access. Normal builds never run this.
#
#   server/update_sources.sh [name...]     (default: all)
set -euo pipefail
SERVER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SERVER_DIR}/versions.env"
DEST="${SERVER_DIR}/third_party"
TMP="$(mktemp -d)"; trap 'rm -rf "${TMP:?}"' EXIT
mkdir -p "${DEST}"

for entry in "${SERVER_SOURCES[@]}"; do
  IFS='|' read -r name url version pin license <<<"${entry}"
  [[ $# -eq 0 || " $* " == *" ${name} "* ]] || continue
  echo "==> ${name} ${version}"
  dir="${TMP}/${name}"; mkdir "${dir}"
  if [[ "${pin}" == sha256:* ]]; then
    curl -fsSL --retry 3 "${url}" -o "${dir}.archive"
    echo "${pin#sha256:}  ${dir}.archive" | sha256sum -c --quiet
    tar -xf "${dir}.archive" -C "${dir}" --strip-components=1
  else
    git init -q "${dir}"
    git -C "${dir}" remote add origin "${url}"
    # Left out because no build step reads them:
    case "${name}" in
      amf) git -C "${dir}" sparse-checkout set --no-cone /LICENSE.txt /amf/public/include/ ;; # large third-party binaries
      openh264) git -C "${dir}" sparse-checkout set --no-cone '/*' '!/res/' ;;                 # 60 MB of test videos
    esac
    git -C "${dir}" fetch -q --depth 1 --filter=blob:none origin "${pin}"
    git -C "${dir}" checkout -q --detach FETCH_HEAD
    git -C "${dir}" submodule -q update --init --recursive --depth 1
    [[ "$(git -C "${dir}" rev-parse HEAD)" == "${pin}" ]] || { echo "${name}: commit mismatch" >&2; exit 1; }
  fi
  tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --exclude=.git \
    -C "${TMP}" -cf - "${name}" | xz -9e -T1 > "${DEST}/${name}.tar.xz"
done
cd "${DEST}" && sha256sum -- *.tar.xz > SHA256SUMS
