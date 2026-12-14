#!/usr/bin/env bash
# Prints the GS_FEATURES this CI run builds and smokes. Input: GS_FEATURES (the repo variable).
# Pull requests and runs setting CI_FORCE_STAGED=1 (ci.yml nightly schedule) add `voice`
# (V-native, 4-Dec: merges RECORD_AUDIO so the gate proves flag-on; main proves flag-off),
# `lockdone` (lead, 24-Nov), `timers` (cut T1, 24-Nov) and `health` (cut H1, 24-Nov; also merges
# the Health Connect manifest) so the emulator proves those paths before the flags ship. A value
# that already has a flag (or is exactly `all`) is left as is. main pushes and dogfood-latest keep
# the repo variable unchanged, so their smoke proves the shipped flag set.
# The T1 nightly (timers-nightly.yml) adds only `timers` via CI_FORCE_TIMERS=1 (without CI_FORCE_STAGED).
set -euo pipefail
f="${GS_FEATURES:-}"
add() {
  case ",$f," in
    ",all," | *",$1,"*) ;;
    ",,") f="$1" ;;
    *) f="$f,$1" ;;
  esac
}
if [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ] || [ "${CI_FORCE_STAGED:-}" = "1" ] || [ "${CI_FORCE_TIMERS:-}" = "1" ]; then
  if [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ] || [ "${CI_FORCE_STAGED:-}" = "1" ]; then
    add lockdone; add health; add voice
  fi
  add timers
fi
echo "$f"
