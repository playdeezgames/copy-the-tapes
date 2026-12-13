#!/usr/bin/env bash
# Soak tests (December 12, 2026): random play through real commands, checking invariants and that the hands
# can always be emptied, plus the money checks. Prints every trap found. Extra -define flags pass through,
# e.g. tools/qa-soak.sh -define:SOAK_RUNS=1000 -define:SOAK_NO_OPERATOR=true
set -euo pipefail
cd "$(dirname "$0")/.."
odin test game -define:ODIN_TEST_THREADS=1 -o:speed -define:QA_SOAK=true "$@" \
	-define:ODIN_TEST_NAMES=game.soak_random_play,game.soak_money_traps,game.soak_master_economy 2>&1 |
	grep -E "TRAP|^  |soak|after the first|^master |^ *[0-9]+ +[0-9]|^life|lives whose|Finished|failed"
