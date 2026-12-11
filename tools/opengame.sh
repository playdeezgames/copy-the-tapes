#!/usr/bin/env bash
# Build the shipping wasm into build/opengame/ for OpenGame (opengame.json's build.command and output).
# Same as the Pages build, minus the footer's links line: OpenGame's sandboxed frame blocks popups and
# top-level navigation, so the links would do nothing there (the user's call, December 11, 2026).
# The credits and the AI-agent line stay. Does not commit, push or deploy.
set -euo pipefail
cd "$(dirname "$0")/.."
tools/build.sh --size
rm -rf build/opengame
mkdir -p build/opengame
cp -r build/web/. build/opengame/
python3 -I - build/opengame/index.html <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
s, n = re.subn(r"<br>\s*<a href=[^\n]*more games</a>", "", s)
if n != 1:
    sys.exit("opengame.sh: footer links line not found in index.html")
open(p, "w").write(s)
PY
echo "build/opengame/ ready: $(du -sh build/opengame | cut -f1)"
