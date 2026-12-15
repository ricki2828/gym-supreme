#!/usr/bin/env bash
# emulator_budget.sh <name> <budget> <command...>: run one emulator drill under a wall-clock budget.
# A hang fails the job at the budget, naming the drill, with a device dump, not at the 40-minute
# job cap. Always prints how long the drill took, so budgets can be tuned from green runs.
#   tools/emulator_budget.sh smoke 8m tools/emulator_smoke.sh <apk> <pkg>
# The inner scripts bound their own adb calls (tools/emulator_common.sh); this is the outer net
# for a hang in anything else (a sleep loop, grep on a stuck pipe, the emulator itself).
set -uo pipefail
NAME="${1:?name}"; BUDGET="${2:?budget, e.g. 8m}"; shift 2
export ADB_PHASE_FILE="${TMPDIR:-/tmp}/emu_phase.$$"
start=$(date +%s)
# timeout signals the whole process group; --kill-after covers a script that ignores TERM.
timeout --kill-after=15 "$BUDGET" "$@"
rc=$?
dur=$(( $(date +%s) - start ))
if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
  echo "::error::emulator drill '$NAME' exceeded its $BUDGET budget (ran ${dur}s) and was stopped; device dump follows" >&2
  last="$(cat "$ADB_PHASE_FILE" 2>/dev/null || echo unknown)"
  echo "::error::$NAME was in phase: $last" >&2
  . "$(dirname "$0")/emulator_common.sh"
  ADB_SCRIPT="$NAME"; ADB_PHASE="stopped at: $last"
  adb_dump >&2
  exit 1
fi
echo "emulator drill '$NAME': exit $rc after ${dur}s (budget $BUDGET)"
exit "$rc"
