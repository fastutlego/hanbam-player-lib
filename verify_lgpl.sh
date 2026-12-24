#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLAGS_FILE="${SCRIPT_DIR}/configure_flags.sh"

fail() { echo "[FAIL] $1" >&2; exit 1; }
pass() { echo "[PASS] $1"; }

[[ -f "${FLAGS_FILE}" ]] || fail "Missing configure_flags.sh"
source "${FLAGS_FILE}"

for req in "--enable-shared" "--disable-static" "--disable-gpl" "--disable-nonfree"; do
  grep -Fq -- "${req}" "${FLAGS_FILE}" || fail "Missing required flag: ${req}"
done
grep -Eq -- '--enable-(gpl|nonfree)\b' "${FLAGS_FILE}" && fail "Forbidden GPL/nonfree flag detected"

BRAND_A="d""o""l""b""y"
BRAND_B="d""t""s"
FORBIDDEN_DEC="(h264|hevc|vvc|aac|aac_fixed|aac_latm|truehd|mlp|dca|${BRAND_B})"
grep -E -- '--enable-decoder=' "${FLAGS_FILE}" | grep -Eq "${FORBIDDEN_DEC}" && fail "Forbidden patented decoder enabled"
pass "LGPL v2.1 configure flags verified"

if grep -RInEi --exclude=verify_lgpl.sh --exclude-dir=.git "\\b(${BRAND_A}|${BRAND_B})\\b" "${SCRIPT_DIR}"; then
  fail "Restricted commercial audio trademark detected"
fi
pass "Trademark scan clean"

TMP_BIN="$(mktemp /tmp/hanbam_player_lib_test.XXXXXX)"
trap 'rm -f "${TMP_BIN}"' EXIT
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror \
  -I "${SCRIPT_DIR}/native/include" \
  "${SCRIPT_DIR}/native/src/hanbam_ffmpeg_bridge.c" \
  "${SCRIPT_DIR}/native/tests/test_ffmpeg_wrapper.c" \
  -lm -o "${TMP_BIN}"
"${TMP_BIN}"
pass "Pure FFmpeg C11 wrapper unit tests passed"
echo "[OK] hanbam-player-lib verification passed."
