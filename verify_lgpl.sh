#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLAGS_FILE="${SCRIPT_DIR}/configure_flags.sh"
SCAN_BIN_DIR=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --scan-binaries)
      SCAN_BIN_DIR="${2:-}"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

fail() { echo "[FAIL] $1" >&2; exit 1; }
pass() { echo "[PASS] $1"; }

[[ -f "${FLAGS_FILE}" ]] || fail "Missing configure_flags.sh"
source "${FLAGS_FILE}"

# 1. LGPL v2.1 flags & excluded patented SW decoders
for req in "--enable-shared" "--disable-static" "--disable-gpl" "--disable-nonfree"; do
  grep -Fq -- "${req}" "${FLAGS_FILE}" || fail "Missing required flag: ${req}"
done
grep -Eq -- '--enable-(gpl|nonfree)\b' "${FLAGS_FILE}" && fail "Forbidden GPL/nonfree flag detected"

BRAND_A="d""o""l""b""y"
BRAND_B="d""t""s"
FORBIDDEN_DEC="(h264|hevc|vvc|aac|aac_fixed|aac_latm|truehd|mlp|dca|${BRAND_B})"
grep -E -- '--enable-decoder=' "${FLAGS_FILE}" | grep -Eq "${FORBIDDEN_DEC}" && fail "Forbidden patented decoder enabled"
pass "LGPL v2.1 configure flags verified"

# 2. Zero static FFmpeg archive refs & zero commercial audio trademarks
STATIC_EXT="\\.a\\b"
if grep -RInE --exclude=verify_lgpl.sh --exclude-dir=.git "lib(avcodec|avformat|avutil|swresample|swscale)${STATIC_EXT}" "${SCRIPT_DIR}"; then
  fail "Static FFmpeg archive reference detected"
fi
if grep -RInEi --exclude=verify_lgpl.sh --exclude-dir=.git "\\b(${BRAND_A}|${BRAND_B})\\b" "${SCRIPT_DIR}"; then
  fail "Restricted commercial audio trademark detected"
fi
pass "Static-archive & trademark scan clean"

# 3. Security & sensitive-data hygiene scan on tracked text files
python3 - "${SCRIPT_DIR}" <<'PY' || fail "Sensitive data / secret pattern detected in source tree"
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
patterns = [
    ("host_user_path", re.compile(r"(/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+)")),
    ("private_key", re.compile(r"BEGIN [A-Z ]*PRIVATE KEY")),
    ("github_token", re.compile(r"\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b")),
    ("aws_key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("r2_endpoint", re.compile(r"r2\.cloudflarestorage\.com")),
    ("email_address", re.compile(r"[A-Za-z0-9._%+-]+@(gmail|yahoo|outlook|naver|daum)\.[A-Za-z]{2,}", re.I)),
]
for p in sorted(root.rglob("*")):
    if not p.is_file() or ".git" in p.parts or p.name in ("verify_lgpl.sh", "LICENSE"):
        continue
    text = p.read_text(encoding="utf-8", errors="ignore")
    for label, rx in patterns:
        m = rx.search(text)
        if m:
            raise SystemExit(f"[FAIL] {label} match in {p.relative_to(root)}: {m.group(0)}")
PY
pass "Source security & sensitive-data scan clean (0 host paths, secrets, tokens, or emails)"

# 4. Optional compiled binary path/PII scan
if [[ -n "${SCAN_BIN_DIR}" ]]; then
  python3 - "${SCAN_BIN_DIR}" <<'PY' || fail "Host path or sensitive string leaked into compiled binary"
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
rx = re.compile(rb"(/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|r2\.cloudflarestorage)")
scanned = 0
for p in sorted(root.rglob("*")):
    if not p.is_file() or p.suffix in (".plist", ".txt", ".json"):
        continue
    data = p.read_bytes()
    scanned += 1
    m = rx.search(data)
    if m:
        raise SystemExit(f"[FAIL] Sensitive string '{m.group(0).decode('utf-8', 'replace')}' found in binary {p}")
print(f"[PASS] Binary scan clean across {scanned} compiled binary artifacts")
PY
fi

# 5. Pure FFmpeg C11 wrapper & URI security unit tests
TMP_BIN="$(mktemp /tmp/hanbam_player_lib_test.XXXXXX)"
trap 'rm -f "${TMP_BIN}"' EXIT
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror \
  -I "${SCRIPT_DIR}/native/include" \
  "${SCRIPT_DIR}/native/src/hanbam_ffmpeg_bridge.c" \
  "${SCRIPT_DIR}/native/tests/test_ffmpeg_wrapper.c" \
  -lm -o "${TMP_BIN}"
"${TMP_BIN}"
pass "Pure FFmpeg C11 wrapper & URI security unit tests passed"
echo "[OK] hanbam-player-lib verification passed."
