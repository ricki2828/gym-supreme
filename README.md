# Gym Supreme

Local-only Android strength log (Flutter + a thin Kotlin service). Phase 0: repo, CI, signing,
theme package, Pigeon skeleton and the lock-screen spike.

## Layout

| Path | What | Owner (phase 0) |
|---|---|---|
| `lib/` | App | A, then B for `lib/spike/` |
| `packages/supreme_ui` | Theme copied from Run Supreme plus LIT tokens | A |
| `packages/gym_engine` | Pure Dart engine and exercise data | C |
| `android/app` | Android app; Gradle config is A's, Kotlin sources B's | A / B |
| `android/core` | Pure Kotlin: journal codec, timers, HR parse (standalone Gradle build) | B |
| `pigeons/` | Flutter/Kotlin channel contract; generated output committed | A |
| `tools/` | CI and emulator scripts | A |

## Rules

- No location permission, and no INTERNET or Health Connect permission unless the build's `GS_FEATURES`
  names the feature that needs it (`health`; `coach_nl`, the sentence box; `coach_sync`, gym sessions for the coach). CI fails the build if one
  appears without its flag. `coach_nl` and `coach_sync` are opt-in: `all` does not turn them on.
- Gym sessions for the coach (`coach_sync`, off until "Turn on" in Settings): start, end and whether legs were
  trained go to `PUT /v1/gym/session/{id}`, the last 14 days and then each change. Never an exercise, weight, note
  or heart rate. State in `files/coach_sync.json` (not backed up). "Stop and remove" deletes them on the server.
  Same key as below.
- The sentence box (`coach_nl`) is the only other code that talks to a server. After he taps Allow, the sentence
  he typed, his gym names and the app's own lists of blocks and equipment go to `POST /v1/gym/edit`
  (up to ~35 s, so the client waits 45 s; 401/404/422/429/5xx and timeouts open the guided editor). Never
  workouts, dates, weights or body data. The server is a hostname constant (`GS_NL_URL` can override it);
  there is NO token in the build: "Link coach" in Settings enrols this phone (`POST /v1/enrol/start
  {app: gym}`, a Telegram code, `/v1/enrol/confirm`) and keeps the key in a private file (`files/coach_link`,
  outside the Auto Backup allowlist). "Unlink coach" revokes it. Off until Allow; revoke in Settings.
- No Gradle on the dev host: builds run in CI only.
- Public repo: run `tools/install_hooks.sh` once per clone (pre-push secret scan). Never commit a
  keystore, `local.properties` or `.env`.
- Pigeon: `dart run pigeon --input pigeons/platform_api.dart`, commit the output.
- Contract fixtures in `android/core/src/test/fixtures/contract` are copied to
  `packages/gym_engine/test/fixtures/contract`; CI fails on drift.
- Every PR goes through `ci-gate` plus a different-engine review before merge.

## CI

`.github/workflows/ci.yml`: secret scan, analyze/test/Pigeon drift, core tests, debug APK + lint,
signed dogfood APK with permission gate, emulator smoke on API 29/33/34/36, install-over of build
N on N-1 (API 36). Main publishes the phone APK to the prerelease `dogfood-latest`.
