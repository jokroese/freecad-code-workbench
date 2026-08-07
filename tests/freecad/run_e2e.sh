#!/usr/bin/env bash
# Run the headless end-to-end test under FreeCADCmd.
# Usage: tests/freecad/run_e2e.sh   (or FREECADCMD=/path/to/freecadcmd tests/freecad/run_e2e.sh)
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

FCCMD="${FREECADCMD:-}"
if [ -z "$FCCMD" ]; then
  CANDIDATES=(
    freecadcmd
    FreeCADCmd
    /Applications/FreeCAD.app/Contents/Resources/bin/freecadcmd
    /Applications/FreeCAD.app/Contents/MacOS/FreeCADCmd
    /usr/lib/freecad/bin/FreeCADCmd
  )
  for c in "${CANDIDATES[@]}"; do
    if command -v "$c" >/dev/null 2>&1; then FCCMD="$(command -v "$c")"; break; fi
    if [ -x "$c" ]; then FCCMD="$c"; break; fi
  done
fi
if [ -z "$FCCMD" ]; then
  echo "freecadcmd not found — set FREECADCMD=/path/to/freecadcmd" >&2
  exit 2
fi

echo "using: $FCCMD"

# Stream through tee rather than capturing into a variable: freecadcmd's
# stdout is a pipe here, so Python block-buffers it, and a crash mid-run
# would otherwise discard every line the test had printed — which is how a
# segfault turns into a bare "exit code 1" with no output at all.
LOG="$(mktemp -t fc_code_e2e_log.XXXXXX)"
VERDICT="$(mktemp -t fc_code_e2e_verdict.XXXXXX)"
trap 'rm -f "$LOG" "$VERDICT"' EXIT
(cd "$ROOT" && FC_CODE_ADDON_DIR="$ROOT" FC_CODE_E2E_LOG="$VERDICT" PYTHONUNBUFFERED=1 \
    "$FCCMD" tests/freecad/e2e_test.py 2>&1) | tee "$LOG"
fc_status=${PIPESTATUS[0]}

echo "freecadcmd exit status: $fc_status"
if [ "$fc_status" -ge 128 ]; then
  echo "freecadcmd died on signal $((fc_status - 128)) — output above may be truncated" >&2
fi

# The conda-forge Linux build discards freecadcmd's stdout when it is not a
# tty (banner included), so on that build the run above prints no results at
# all. Surface them from the file the test wrote — but only when the stream
# did not already carry them, or a working build prints everything twice.
if ! grep -q "E2E RESULT" "$LOG"; then
  echo "--- stdout carried no results; recovered from FC_CODE_E2E_LOG ---"
  cat "$VERDICT"
fi

# freecadcmd exit codes are unreliable across versions; trust the marker.
grep -q "E2E RESULT: PASS" "$VERDICT"
