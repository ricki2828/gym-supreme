# Gym Supreme navigation map (Ledger tab shell, G0 and G5)

Bottom tabs, decided 3 Dec: **Today | History | Progress | Settings** (same set as Run Supreme). Each tab rebuilds on every visit, so Today, History and Progress are fresh; a pushed screen (live workout, editor) sits on top of the tab bar and returning lands on the tab you left.

"From tab root" counts taps after you are on that tab. "From launch" adds the tab tap. The reach test is `test/screens/nav_reach_test.dart`, one test per row it can assert.

| Screen / flow | Old place | New place | From tab root | From launch | Test key / proof |
|---|---|---|---|---|---|
| Today | Tab 1 | Today tab (default) | 0 | 0 | `GYM SUPREME`, `today.last_workout` |
| Resume card | Today, top | Today, top (unchanged) | 0 | 0 | `LIFT 1 OF` text |
| Picker | Today > Pick muscles / LIGHT SOMETHING UP | same | 1 | 1 | `PickerScreen` |
| Live | Resume card > Resume, or Picker > Start | same (in-session) | 1 from Resume | 1 from Resume | `LiveScreen` |
| Post-workout | After Finish | same (in-session) | n/a | n/a | flows_test (not in reach test) |
| Session summary | After Finish (flag `summary`), or Workout detail > Summary | same | n/a | n/a | session_summary_flow_test |
| Timer picker | Live > Add timer | same (in-session) | n/a | n/a | live tests (not in reach test) |
| History | Today, below the hero | **History tab** | 0 | 1 | `HISTORY`, `today.history_all` |
| Last workout card | (new) | Today, under the start button; opens History | 1 | 1 | `today.last_workout` |
| History search | Today > See all | History > Search | 1 | 2 | `history.search` |
| Workout detail | Today > history row | History > row | 1 | 2 | `WorkoutDetailScreen` |
| Progress | Tab 4 | Progress tab | 0 | 1 | `PROGRESS` |
| Lift page / dashboard | Progress > lift | same | 1 | 2 | `lift.page` (flag `liftpage`) else `progress.sheet` |
| Body map | Body tab (tab 2) | Progress > Body switch (Lifts / Body) | 1 | 2 | `BodyScreen`, `DAYS SINCE` |
| Profile (birth year, sex, weigh-ins) | Progress > Profile | Settings > Profile (also Progress > Profile) | 1 | 2 | `profile.year` |
| Gyms editor | Gyms tab (tab 3), kept mounted | Settings > Gyms, a pushed route with an unsaved-changes guard (B28) | 1 | 2 | `ON THE FLOOR` save bar, `gym.back` |
| Weight list | Gyms tab > kit row | Settings > Gyms > kit row | 2 | 3 | `WeightListScreen` |
| Plate pairs | Gyms tab > Plates row (flag `plates`) | Settings > Plates (current gym), or Gyms > Plates row | 1 | 2 | `PlatePairsScreen` (flag `plates`) |
| Starting weights | Today (empty history) or Gyms tab | Settings > Starting weights (Today still offers it while history is empty) | 1 | 2 | `start.list` |
| Notification access | Today banner "Turn on" | Settings > Notifications (opens the system page); Today banner stays while they are off | 1 | 2 | host `openSettings` call |
| Diagnostics | Today, bottom button | Settings > Diagnostics, last row, dogfood/debug builds only (G5) | 1 | 2 | `home.diagnostics` |

## What the reach test does not assert

- Post-workout, Session summary, Timer picker: they sit behind a running session (Finish, Live menu), so the "two taps from a tab root" rule does not apply. Their flows are covered by `flows_test.dart`, `session_summary_flow_test.dart` and the live tests.
- Notification access is an Android settings page, not a screen of ours; the test proves the host call, not a rendered screen.
- Live from the picker is three taps with flags off (Pick muscles, a muscle, START); with the rotation hero it is one (Start). The reach test covers the Resume path.

## Settings rows (spec section 3)

Menu rows only (label, value in `text2`, chevron); nothing here is an instant on/off, so no toggles, and no prose under a row. Groups: YOU (Profile), TRAINING (Gyms, Starting weights, Plates), PHONE (Notifications, when the host can open them), DEBUG (Diagnostics, only when `onOpenDiagnostics` is wired).
