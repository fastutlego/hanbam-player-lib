#!/usr/bin/env bash
# Installs build tools. Ubuntu: run as root (used inside the containers of build_all.sh). macOS: Homebrew.
set -euo pipefail
if [[ "$(uname -s)" == Darwin ]]; then
  brew install nasm meson ninja autoconf automake libtool pkg-config
  exit 0
fi
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends ca-certificates git build-essential cmake meson ninja-build nasm \
  autoconf automake libtool pkg-config patchelf python3 rsync xz-utils zip curl
if [[ "${1:-}" == windows-x64 ]]; then
  apt-get install -y -qq --no-install-recommends gcc-mingw-w64-x86-64-win32 g++-mingw-w64-x86-64-win32
fi
