#!/usr/bin/env bash
# THROWAWAY proof: inner <name>. Run via emulator_budget.sh so the exit code is reported.
set -uo pipefail
cd "$(dirname "$0")/.."
. tools/emulator_common.sh
case "${1:-}" in
  subshell)
    phase "proof: hung adb inside \$(...) || true"
    x=$(ADB_T=5 adb shell sleep 60 || true)
    echo "PROOF-FAIL: main script survived the hung call (x='$x')"; exit 0 ;;
  direct)
    phase "proof: hung adb direct"
    ADB_T=5 adb shell sleep 60
    echo "PROOF-FAIL: main script survived"; exit 0 ;;
  budget)
    phase "proof: budget-only hang (adb default 60s > 20s budget)"
    adb shell sleep 90
    echo "PROOF-FAIL: survived"; exit 0 ;;
esac
