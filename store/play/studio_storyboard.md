# Gym Supreme: studio showcase storyboard

Status: storyboard only. Nothing is filmed or uploaded. Stills come from `build_studio_showcase.py` (2D studio composite of fixture goldens, no depth of field). Real listing shots and clips are recorded on the Pixel 8 Pro (light theme, 1080 x 2400, fixture data only, no real history on screen) and need Ricki's go before any upload.

Hardware: clean unbranded bezel, no logos, no partnership copy. Frame geometry per `device-frames`; film grammar per `filming-software` (open close not wide, hard cuts, stay on the product).

## Stills (the six screens)
| # | Screen | Source golden | Headline |
|---|---|---|---|
| 1 | Today, rotation hero | `ledger_tab_today_rotation_default` | Today's lift, ready |
| 2 | Live set | `ledger_live_set_default` | Log a set in one tap |
| 3 | Rest timer | `ledger_live_rest_next_default` | Rest, then what's next |
| 4 | Lift page | `ledger_lift_default` | See every lift trend |
| 5 | Progress / body map | `ledger_dashboard_default` | Your whole body, mapped |
| 6 | Post-workout | `post_workout` | Light up the muscles. Hit a PB. |

Goldens are cover-cropped from the top onto a 360 x 800 screen (long ones lose their bottom); a 36 px status band is reserved so the camera never covers content.

## 20 s hero loop (1080 x 1920, 30 fps, real device recording as a texture)
| # | Shot | Move | Length | What plays |
|---|---|---|---|---|
| 1 | Live set, macro on the weight stepper | static, then push to DONE | 3 s | 22 kg rolling to 22.5 (`RollText`) |
| 2 | DONE | hard cut, close | 3 s | weighted press 0.97, chalk burst, set ring draws |
| 3 | Rest, macro on the clock | slow pull back | 4 s | `RollDigits` clock rolling, rest bar draining |
| 4 | Rest to next exercise | cut wide | 3 s | U5 title flies from "what's next" to the live hero (only if `kExerciseBoundaryMorph` passed profiling) |
| 5 | Post-workout, body map | push in | 4 s | muscles ignite hardest group first |
| 6 | PB card | hold | 3 s | PB weight climbs, ring, NEW PB pop |

Cut on the action; no transition effects. Reduce-motion variant: shots 1, 2, 5, 6 only, final states.

## Before it ships
- Record on device; goldens are test renders (font and colour differ).
- Check 0 janky frames in profile mode for every motion shown.
- Ricki approves, then any upload.
