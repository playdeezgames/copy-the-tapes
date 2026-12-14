#!/usr/bin/env bash
# A scripted playthrough (December 14, 2026): real commands at a human pace, logging each order's time and
# money, the purchases, the waiting and every refusal. Extra -define flags pass through, e.g.
# tools/qa-play.sh -define:PLAY_ORDERS=15
set -euo pipefail
cd "$(dirname "$0")/.."
odin test game -define:ODIN_TEST_THREADS=1 -o:speed -define:QA_SOAK=true "$@" \
	-define:ODIN_TEST_NAMES=game.soak_playthrough 2>&1 | grep -vE '^\[(INFO|DEBUG)\]|^$|^\[.*\] \[' || true
