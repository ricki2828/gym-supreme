# Sourced by the emulator scripts. Boot wait, launch, marker log, fatal check.
#
# FAIL FAST (t88, 4-Dec): a hung adb call must fail in seconds with its phase and a device dump,
# never sit until the 40-minute job cap (API 29 emom hang, job 145198970983). Sourcing this file
# shadows `adb` with a function that runs every call under `timeout`:
#   default 60 s; install / wait-for-device 180 s; `am start -W` 90 s; bmgr 150 s.
#   ADB_T=<secs> adb ...   overrides one call.
# On a timeout it prints `::error::` with the script, the phase and the command, dumps the
# device (adb devices, window focus + keyguard, power wakefulness, last 80 logcat lines), then
# TERMs the script (trap below), so even a call inside $(...) or `|| true` ends the run.
# Name each step with `phase "<what>"` before it; boot_wait, launch and fatal_check do it.
ADB_BIN="$(type -P adb || true)"
ADB_SCRIPT="$(basename "${0:-script}" .sh)"
ADB_PHASE="start"
ADB_HUNG_MARK="${TMPDIR:-/tmp}/adb_hung.$$"
phase() {
  ADB_PHASE="$*"; echo "[$ADB_SCRIPT] phase: $ADB_PHASE" >&2
  # emulator_budget.sh reads the last phase from here when it has to stop the script.
  [ -z "${ADB_PHASE_FILE:-}" ] || echo "$ADB_PHASE" > "$ADB_PHASE_FILE" 2>/dev/null || true
}
# adb_dump: what the device was doing; every call bounded and unwrapped (no recursion).
adb_dump() {
  local t=10
  echo "::group::device dump ($ADB_SCRIPT, phase: $ADB_PHASE)"
  echo "--- adb devices"; timeout "$t" "$ADB_BIN" devices 2>&1 || echo "(timed out)"
  echo "--- window focus / keyguard"
  timeout "$t" "$ADB_BIN" shell dumpsys window 2>&1 | grep -E 'mCurrentFocus|isKeyguardShowing|mDreamingLockscreen|mKeyguardShowing' | head -n 8 || echo "(none or timed out)"
  echo "--- power"
  timeout "$t" "$ADB_BIN" shell dumpsys power 2>&1 | grep -E 'mWakefulness=|mHoldingDisplaySuspendBlocker|Display Power' | head -n 4 || echo "(none or timed out)"
  echo "--- logcat (last 80 lines)"
  timeout 20 "$ADB_BIN" logcat -d -t 80 2>&1 || echo "(timed out)"
  echo "::endgroup::"
}
adb_hung() { # adb_hung <secs> <args...>
  # Only the first hang reports (the EXIT trap of a script may call adb again).
  [ -e "$ADB_HUNG_MARK" ] && return 0
  : > "$ADB_HUNG_MARK"
  echo "::error::$ADB_SCRIPT: adb call hung for over ${1}s in phase '$ADB_PHASE' (full call: adb ${*:2})" >&2
  adb_dump >&2
  kill -TERM $$ 2>/dev/null || true
}
trap 'echo "[$ADB_SCRIPT] terminated in phase: $ADB_PHASE" >&2; exit 1' TERM
adb() {
  local t="${ADB_T:-60}" rc
  if [ -z "${ADB_T:-}" ]; then
    case "$1" in
      install|wait-for-device) t=180 ;;
    esac
    case "$*" in
      *"am start -W"*) t=90 ;;
      *bmgr*) t=150 ;;
    esac
  fi
  timeout --kill-after=5 "$t" "$ADB_BIN" "$@" && return 0
  rc=$?
  if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then adb_hung "$t" "$@"; fi
  return "$rc"
}
boot_wait() {
  phase "boot_wait"
  adb wait-for-device
  local n=0
  until [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = "1" ]; do
    n=$((n + 1))
    if [ "$n" -gt 150 ]; then echo "::error::$ADB_SCRIPT: boot_completed not set after 5 minutes" >&2; adb_dump >&2; exit 1; fi
    sleep 2
  done
  # Hosted-runner emulators are still starting GMS when adb is up; a GMS ANR dialog can steal
  # the first launch.
  sleep 15
  adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1 || true
}
# launch <pkg>: explicit start, retried once; true when the process is up.
launch() {
  local pkg="$1" i
  phase "launch $pkg"
  for i in 1 2; do
    adb shell am start -W -n "$pkg/app.gymsupreme.MainActivity" > /dev/null || true
    sleep 12
    adb shell pidof "$pkg" > /dev/null && return 0
    echo "launch $i of $pkg did not come up; closing system dialogs"
    adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1 || true
    sleep 5
  done
  if [ "$(timeout 10 adb get-state 2>/dev/null | tr -d '\r')" != "device" ]; then
    echo "emulator went away during launch (runner infra, not an app crash); re-run the job" >&2
  fi
  return 1
}
# marker_line: the newest install-marker log line (MainActivity.InstallMarker).
marker_line() { timeout 30 adb logcat -d -s GymSupreme/install:I | grep 'install marker=' | tail -1 || true; }
# marker_first: the first marker line since the last logcat -c. An activity recreate logs a
# second line with fresh=false (seen once on API 34), so "fresh install" checks read the first.
marker_first() { timeout 30 adb logcat -d -s GymSupreme/install:I | grep 'install marker=' | head -1 || true; }
# fatal_check <pkg> <phase>: fails on any crash of OUR process in logcat: a Java/Kotlin
# exception (AndroidRuntime), a native crash (tombstone ">>> pkg <<<" from DEBUG/crash_dump) or
# an unhandled Dart error (`E flutter` with Unhandled Exception or [FATAL]; plain engine
# E-level diagnostics such as GPU fallbacks on swiftshader are not failures).
fatal_check() {
  phase "fatal_check $2"
  local log; log="$(timeout 60 adb logcat -d)" || { echo "logcat read failed during $2" >&2; exit 1; }
  if "$(dirname "${BASH_SOURCE[0]}")/app_fatal.sh" "$1" <<< "$log" > /tmp/fatal.log; then
    echo "fatal exception during $2:" >&2; cat /tmp/fatal.log >&2; exit 1
  fi
  if grep -F ">>> $1 <<<" <<< "$log" > /tmp/fatal.log; then
    echo "native crash during $2:" >&2; grep -E ' F (DEBUG|libc) ' <<< "$log" | tail -n 60 >&2; exit 1
  fi
  if grep -E ' E flutter .*(Unhandled Exception|\[FATAL)' <<< "$log" > /tmp/fatal.log; then
    echo "unhandled Dart error during $2:" >&2; cat /tmp/fatal.log >&2; exit 1
  fi
}
