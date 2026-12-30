#!/usr/bin/env bash
# Permission gate (plan 7, R1) on the BUILT APK's merged manifest, not the source manifest:
# plugins and Flutter's debug/profile manifests merge in (debug builds always carry INTERNET for
# the Flutter tool, so run this on release builds only).
# - Exact allowlist over uses-permission AND uses-permission-sdk-23: anything new (INTERNET,
#   location, Health Connect, CAMERA, AD_ID...) fails until it is added here on purpose.
# - Every allowlisted permission must be present.
# - BLUETOOTH_SCAN must carry usesPermissionFlags=neverForLocation.
# - Health Connect (0.3 H1): with `health` in GS_FEATURES (the build's own, from the environment)
#   exactly android.permission.health.WRITE_EXERCISE and (0.4.1, bodyweight import) READ_WEIGHT are
#   added to the allowlist and required; without it, they are forbidden like any other extra.
#   Nothing else from Health Connect, ever.
# - Voice (0.5, flag `voice`): with `voice` in GS_FEATURES exactly android.permission.RECORD_AUDIO is
#   added to the allowlist and required; without it, it is forbidden like any other extra (no
#   microphone permission may ever ship in a flag-off build). Never INTERNET: speech is on the phone.
# - Sentence box, gym sessions for the coach and desk-deck bests (flags `coach_nl`, `coach_sync`, `best_sync`): with any NAMED in GS_FEATURES (`all` does not count: it is
#   opt-in, like Gradle's nlManifest) exactly android.permission.INTERNET is added to the allowlist and
#   required; without it, INTERNET is forbidden like any other extra. Only these three talk to a server.
# Usage: GS_FEATURES=... tools/check_manifest_permissions.sh <apk> <build-tools-dir> <package>
set -euo pipefail
APK="${1:?apk}"; BT="${2:?build-tools dir}"; PKG="${3:?package}"
allowed="android.permission.BLUETOOTH_CONNECT
android.permission.BLUETOOTH_SCAN
android.permission.FOREGROUND_SERVICE
android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE
android.permission.FOREGROUND_SERVICE_SPECIAL_USE
android.permission.POST_NOTIFICATIONS
android.permission.VIBRATE
android.permission.WAKE_LOCK"
# Parsed like core/flags/FeatureSet: `all` only as the whole string, else trimmed comma names.
flag_on() {
  local raw="${GS_FEATURES:-}" x
  [ "$raw" = "all" ] && return 0
  IFS=',' read -ra xs <<< "$raw"
  for x in "${xs[@]}"; do x="${x#"${x%%[![:space:]]*}"}"; x="${x%"${x##*[![:space:]]}"}"; [ "$x" = "$1" ] && return 0; done
  return 1
}
# Opt-in flags: only when named, never through `all` (same rule as Features.coach / Gradle nlManifest).
flag_named() {
  local raw="${GS_FEATURES:-}" x
  IFS=',' read -ra xs <<< "$raw"
  for x in "${xs[@]}"; do x="${x#"${x%%[![:space:]]*}"}"; x="${x%"${x##*[![:space:]]}"}"; [ "$x" = "$1" ] && return 0; done
  return 1
}
health_on() { flag_on health; }
voice_on() { flag_on voice; }
if health_on; then
  allowed="$allowed
android.permission.health.WRITE_EXERCISE
android.permission.health.READ_WEIGHT"
  echo "health flag on: WRITE_EXERCISE and READ_WEIGHT required"
else
  echo "health flag off: no Health Connect permission allowed"
fi
if voice_on; then
  allowed="$allowed
android.permission.RECORD_AUDIO"
  echo "voice flag on: RECORD_AUDIO required"
else
  echo "voice flag off: no microphone permission allowed"
fi
if flag_named coach_nl || flag_named coach_sync || flag_named best_sync; then
  allowed="$allowed
android.permission.INTERNET"
  echo "coach_nl, coach_sync or best_sync flag on: INTERNET required"
else
  echo "coach_nl, coach_sync and best_sync flags off: no INTERNET allowed"
fi
# Allowed but not required: androidx.core adds it when a dependency registers receivers.
optional="$PKG.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
dump="$("$BT/aapt" dump permissions "$APK")"
perms="$(sed -n "s/^uses-permission\(-sdk-23\)\{0,1\}: name='\([^']*\)'.*/\2/p" <<< "$dump" | sort -u)"
echo "permissions in $(basename "$APK"):"; sed 's/^/  /' <<< "$perms"
unknown="$(grep -E '^uses-permission' <<< "$dump" | grep -v "name='" || true)"
[ -z "$unknown" ] || { echo "::error::unparsed permission lines: $unknown"; exit 1; }
extra="$(comm -23 <(echo "$perms") <(printf '%s\n%s\n' "$allowed" "$optional" | sort))"
missing="$(comm -13 <(echo "$perms") <(sort <<< "$allowed"))"
[ -z "$extra" ] || { echo "::error::permission(s) not on the allowlist: $(echo $extra)"; exit 1; }
[ -z "$missing" ] || { echo "::error::required permission(s) missing: $(echo $missing)"; exit 1; }
# H1: connect-client's exported bind service ships only with the health flag (the main manifest
# removes it; src/health/AndroidManifest.xml puts it back). Its attributes are printed.
xml="$("$BT/aapt2" dump xmltree --file AndroidManifest.xml "$APK")"
tmpx="$(mktemp)"; printf '%s\n' "$xml" > "$tmpx"
report="$(python3 "$(dirname "$0")/manifest_health_report.py" "$tmpx")"
rm -f "$tmpx"
echo "$report"
svc="$(grep -c 'androidx.health.platform.client.impl.sdkservice.HealthDataSdkService' <<< "$xml" || true)"
if health_on; then
  [ "$svc" -ge 1 ] || { echo "::error::health flag on but HealthDataSdkService is missing"; exit 1; }
  # Exactly as connect-client declares it: enabled, exported, one ACTION_BIND_SDK_SERVICE action.
  svc_line="$(grep -F 'manifest/application/service: ' <<< "$report" | grep -F 'HealthDataSdkService' || true)"
  [ "$(grep -c . <<< "$svc_line")" -eq 1 ] || { echo "::error::expected one HealthDataSdkService element: $svc_line"; exit 1; }
  grep -q 'exported=true' <<< "$svc_line" && grep -q 'enabled=true' <<< "$svc_line" \
    || { echo "::error::HealthDataSdkService must be exported=true enabled=true: $svc_line"; exit 1; }
  acts="$(grep -F 'manifest/application/service/intent-filter/action: ' <<< "$report" || true)"
  [ "$(grep -c . <<< "$acts")" -eq 1 ] && grep -q 'name=androidx.health.platform.client.ACTION_BIND_SDK_SERVICE$' <<< "$acts" \
    || { echo "::error::HealthDataSdkService must have exactly one action, ACTION_BIND_SDK_SERVICE: $acts"; exit 1; }
  echo "HealthDataSdkService: enabled, exported, one ACTION_BIND_SDK_SERVICE action"
else
  [ "$svc" -eq 0 ] || { echo "::error::health flag off but HealthDataSdkService is in the manifest"; exit 1; }
fi
# neverForLocation = 0x10000 on uses-permission BLUETOOTH_SCAN.
printf '%s\n' "$xml" | python3 -c '
import re, sys
blocks = re.split(r"\n\s*E: ", sys.stdin.read())
scan = [b for b in blocks if b.startswith("uses-permission") and "android.permission.BLUETOOTH_SCAN\"" in b]
ok = len(scan) == 1 and re.search(r"usesPermissionFlags\([^)]*\)=(65536|0x0*10000)\b", scan[0])
print("\n".join(scan) or "no BLUETOOTH_SCAN element")
sys.exit(0 if ok else "::error::BLUETOOTH_SCAN lacks usesPermissionFlags=neverForLocation (0x10000)")'
# B-01: the CI self-test alias is exported, so it must stay guarded by a permission apps cannot hold.
printf '%s\n' "$xml" | python3 -c '
import re, sys
blocks = re.split(r"\n\s*E: ", sys.stdin.read())
alias = [b for b in blocks if b.startswith("activity-alias") and "\"app.gymsupreme.SelfTest\"" in b]
ok = len(alias) == 1 and re.search(r":permission\([^)]*\)=\"android\.permission\.DUMP\"", alias[0])
sys.exit(0 if ok else "::error::the .SelfTest alias is missing or not guarded by android.permission.DUMP")'
echo "permission gate ok"
