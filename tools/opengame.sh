#!/usr/bin/env bash
# Build the shipping wasm into build/opengame/ for OpenGame (opengame.json's build.command and output).
# Same as the Pages build, minus the whole footer (the user's calls, December 11, 2026): OpenGame's
# sandboxed frame blocks popups and top-level navigation, so the links would do nothing there, and the
# credits and the AI-agent line live on the in-game About screen (I on the title). Does not commit, push
# or deploy.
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
s, n = re.subn(r"\n<footer>.*?</footer>", "", s, flags=re.S)
if n != 1:
    sys.exit("opengame.sh: footer not found in index.html")
open(p, "w").write(s)
PY
echo "build/opengame/ ready: $(du -sh build/opengame | cut -f1)"
