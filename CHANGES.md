# Release notes

Dogfood releases. The version label is `version:` in pubspec.yaml; API and contract changes are in
packages/gym_engine/API_CHANGES.md and contracts/CHANGES.md.

## Unreleased

Health Supreme on the same phone.

- Today shows one Health row when Health Supreme has a fresh summary: today's score (a dash when
  there is none today), the change against last week, and recovery, HRV and sleep. It never changes
  the suggested workout. Read on the phone only; Gym still has no internet permission for it.
- Tap the strain on a finished workout to open that session in Health Supreme.
- `gymsupreme://today` and `gymsupreme://workout/{id}` open those screens. They never start or
  change anything, and are ignored during a live workout.

## 0.5.0

Voice logging: say your set instead of tapping.

- Hold the HOLD TO SAY button beside DONE and say the set, e.g. "8 at 24", "8 reps", "24 kilos" or
  "same". Let go and it logs the set exactly as DONE would (rest starts, next set comes up) and shows
  "Logged 8 × 24 kg each hand" with Undo. Undo only ever undoes that set.
- Recognition runs on the phone only (Android 12 and later, with the offline speech pack). Nothing is
  sent to the cloud; without on-device recognition the button doesn't show.
- The microphone is asked for the first time you hold the button, never before. After you allow it
  the app says "Microphone on. Hold to say": hold again to speak.
- It refuses rather than guesses. A weight that isn't on that lift's own plates, rack or stack ("Say a
  weight on your plates"), a jump of more than 30% from the shown or last set (two reps either way
  always count), no weight to go on ("Say the weight first") or words it can't place ("Didn't catch
  that") give a short buzz and log nothing.
- With headphones in, it reads the set back ("8 at 24 kilos each hand, logged"). Through the phone
  speaker or a Bluetooth speaker it stays quiet.
- Leaving the screen, pausing the app or letting go without being heard cancels; nothing is logged
  late. With TalkBack, double tap to start and double tap again to log.
- Good swaps rows add + Queue beside Swap in: it puts the lift at the end of the queue and replaces
  nothing. On phones where two buttons would squeeze the lift name, the buttons sit under it, so
  names and reasons are never cut.

## 0.4.2

The Ledger redesign (dark screens, one pastel card) plus your 4-Dec workout feedback.

- Dumbbell weights are per hand: the set screen says "kg each hand", with an EACH HAND tag and the
  both-hands total underneath, so 22 kg means one 22 kg dumbbell in each hand.
- Workouts logged before this build may have both dumbbells added together. A "Check your dumbbell
  weights" card on those workouts offers to halve them, or "They're right". It only changes the
  workout you tap it on, and Undo puts it back. Workouts from this build on never show it, and a
  backup restore doesn't bring it back for workouts you already answered.
- The rest screen is in order: what you just did, the next exercise, then everything else grouped as
  In your plan, Good swaps (with what each one replaces), Not today (with why) and the rest folded
  away. Groups have icons and words, not colour alone. The equipment filters stay, and + Queue is
  still on the In your plan and other rows (Good swaps offer Swap in).
- Live screens, tab bar (Today, History, Progress, Settings) and Diagnostics (under Settings, Debug)
  follow the Ledger look.

## 0.4.1

- Bodyweight from Health Connect: Profile has a new "Import weight from Health Connect" switch
  (dogfood builds with the health flag only). Turn it on, allow weight access on Health Connect's
  screen, and weights that Google Fit, Samsung Health or your scale put there come into your
  bodyweight log when you open the app. Imported days are labelled "Health Connect"; the newest
  reading of a day wins and a later one refreshes it. A weight you typed yourself is never
  replaced. The first import looks back 30 days.
- Needs a phone with Health Connect. Only your weight is read. It goes into the app's own log, and
  into your Android backup and exports like the rest of your data.
- A weight you remove from the log is not brought back by the next import.

## 0.4.0

The 1-Dec overnight run: the Gemini design review's bug list, ten design fixes, and your five asks.

Your five
- Today starts from your rotation: the card shows today's day (e.g. PUSH DAY) with its lifts and one
  big START. "Do Pull instead", "Pick muscles" and the rotation editor sit under it. On a first run,
  "Set starting weights" is on the card. [F1]
- Rest screen planner: a compact rest timer, the next set in one card (Change set / Do later / Order),
  and "Plan next: what's free?": filter by equipment and muscles, then NEXT or + Queue any lift. [F2]
- Fix earlier sets during a workout: the LOG pill in the top bar opens This session; tap Edit
  on any set to change reps and weight together, delete it, or add a set. A fix also corrects later
  sets that copied the typo. [F3]
- One job per section on the set screen: top bar (lift, set, clock, LOG, menu with Finish), the set,
  a Rest pill, and a NEXT strip that opens Order. [F4]
- Much more progress data: tap a lift for its page (best e1RM, best set, 90-day change, e1RM trend,
  best weight at 1, 3, 5, 8, 10, 12 and 15 reps, every session). Progress also shows weekly sets per muscle, a 12-week
  consistency calendar, your streak, and the tonnage average. [F5]

Design fixes
- One way to write a set everywhere, app and lock screen: "10 × 22.5 kg ea" ("ea" = per dumbbell).
- Post-workout PB card shows reps × weight with its unit; one current best per lift under Personal bests.
- Readable selected chips; the gym chip opens a gym switcher; progress columns no longer collide at
  large text; flagged sets get Edit and Ignore; All done shows sets, volume and time; steppers breathe.

Also queued from your list and built tonight
- Shape the plan before Start: 30/45/60 min and swap/remove/add lifts on the Today card. [F9]
- Edit the rotation (add/remove types) and a "trained yesterday" hint on the Today card. [F10]
- History: See all opens search and filters (type, gym, date range). [F19]

Bugs: of the review's 88, 61 were real (16 false positives, 9 design choices, 2 need a phone to
check). All P1s and the P2s are fixed and most P3s; see the run report.

## 0.3.1

- Reordering is easy to find now. Below DONE and the rest panel (scroll a little if you don't see
  them) are "Do later" (shown when the exercise can move) and "Change order", with a line saying
  what is up next. They sit below DONE on purpose, so DONE never moves off the screen. "Change order" opens a list of everything left
  to do, with the exercise you are on tagged NOW.
- "What's next?" after the last set of an exercise: the rest screen shows the exercise that is up next
  as a big card ("starts when the rest ends", Start now), with the other exercises below to tap if the
  machine is taken. Doing nothing works exactly as before. Tapping one makes it the current exercise;
  the rest timer keeps running and the new order survives the app being killed. With no rest, or once
  the rest has run out, the same choice sits under DONE on the next exercise's screen until you log
  a set.
- Dragging is more reliable: hold anywhere on a row to drag it, the handle is a bigger target, and
  every row has a menu with Move up and Move down.

## 0.3.0

- Starting weights: Gyms > Set starting weights (or the button on an empty Today) lists the lifts
  your next push, pull and legs sessions use at that gym first, then every other loaded lift there. Type what you lift now, once; the first
  session of that lift starts there. Once you log it, your history takes over (delete that history
  and it falls back). Not a workout: no PBs, streak or history. Export and import carry them.
  The first set logged from a starting weight counts as a cold start (like a first time with no
  weight), so the one-tap rate still measures only the app's own suggestions; the same holds for
  Done on the lock screen.
- Reorder during a workout: "Do later" moves the current exercise to just after the next one (machine
  taken), and the order list now starts with the current exercise so you can drag it anywhere. Sets
  you already logged stay with their exercise, the rest timer keeps running, and the new order
  survives the app being killed. Lock-screen Done follows the new current exercise.
- Rest screen: change the next set's reps and weight while you rest. The rest screen has its own
  colour now (it used to match Pull days).
- Screen stays on during an active workout; it goes back to normal on pause, finish or discard.
- Gyms: rename and delete a gym. History from a deleted gym stays (shown as "Deleted gym"). A gym
  with a paused workout can't be deleted until you finish or discard it.
- Plate maths (barbell lifts): Gyms > Bar & plates (shows once a barbell or plates are ticked) sets your bar and the plate pairs you have; the
  live screen shows what goes on each side, and the app never suggests a load your plates can't make.
- Timers (ON): EMOM and interval blocks cue from the phone's own scheduler, so they keep time with
  the screen off and the app in the background. Proven on emulators (20 of 20 cues in a 20-minute
  screen-off run, under 60 ms late); not yet on your Pixel, so please run the 20-minute screen-off
  EMOM check and send the Diagnostics export.
- Health Connect: Diagnostics > Health Connect sends finished workouts to Health Connect (strength
  training; Engine sessions go as HIIT), so Body Age can use them. Off until you turn it on;
  "Send past workouts" sends your history and imported workouts. Edits and deletes follow.
- Typed weights: a weight you typed still counts as typed after the app restarts, and Done on the
  lock screen for a set you typed counts as typed (not as a one-tap on the app's suggestion).
- Swap: when a swap can't happen as asked, it says whether the exercise moved or the swap failed.
- New app icon: a barbell in the Run Supreme colours (works with themed icons).
- App size: about 360 KB larger (Health Connect library), in every build.

## 0.2.2

- Lock screen: Done, +1 rep and Skip rest buttons on the workout notification (feature flag
  `lockdone`). Done and +1 rep are not offered on timed sets, blocks, sets with no rep target, or a
  loaded lift with no target weight.
- Import from file: Diagnostics > Import reads an export from another phone (or this one). It shows
  what will be added before anything is written, and it never overwrites or brings back workouts
  already on this phone, including ones you deleted. Your gyms and settings are kept (settings are
  filled in only on a fresh install).
- Clock jumps: an imported workout whose end is before its start (the phone clock stepped back
  during the session) is imported with duration 0 instead of refusing the whole file. The import
  dialogs say how many workouts this applied to.
