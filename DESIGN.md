---
version: alpha
name: Gym Supreme
description: Local-only Android strength log with a lock-screen workout service. Light warm-paper "Ledger" surfaces, one pastel hero per screen, display numerals you can read mid-set.
colors:
  bg: "#F6F5F1"
  card: "#FFFFFF"
  card2: "#ECEDF1"
  divider: "#E1E3E8"
  text: "#14161B"
  text2: "#4A4F5C"
  text3: "#626878"
  success: "#1B7A44"
  warning: "#8A6100"
  error: "#C42B2B"
  accent: "#DC3693"
  accent-soft: "#FCE7F3"
  hero: "#F6CBE0"
  hero-ink: "#160E14"
  hero-ink-muted: "#5C3D4D"
  push: "#D6329A"
  pull: "#2F6BDB"
  legs: "#2E8F1F"
  core: "#D9702E"
  engine: "#7A35CC"
  pb-lime: "#C6F442"
typography:
  display-xl:
    fontFamily: Barlow Condensed
    fontSize: 96px
    lineHeight: 88px
    fontWeight: 800
  display-l:
    fontFamily: Barlow Condensed
    fontSize: 64px
    lineHeight: 60px
    fontWeight: 800
  display-m:
    fontFamily: Barlow Condensed
    fontSize: 44px
    lineHeight: 44px
    fontWeight: 700
  display-s:
    fontFamily: Barlow Condensed
    fontSize: 30px
    lineHeight: 32px
    fontWeight: 700
  title:
    fontFamily: Barlow Condensed
    fontSize: 28px
    lineHeight: 30px
    fontWeight: 800
    letterSpacing: 0.5px
  button:
    fontFamily: Barlow Condensed
    fontSize: 22px
    lineHeight: 24px
    fontWeight: 800
    letterSpacing: 0.5px
  kicker:
    fontFamily: Plus Jakarta Sans
    fontSize: 12px
    lineHeight: 16px
    fontWeight: 700
    letterSpacing: 1.2px
  body-l:
    fontFamily: Plus Jakarta Sans
    fontSize: 17px
    lineHeight: 24px
    fontWeight: 600
  body:
    fontFamily: Plus Jakarta Sans
    fontSize: 15px
    lineHeight: 21px
    fontWeight: 400
  caption:
    fontFamily: Plus Jakarta Sans
    fontSize: 13px
    lineHeight: 18px
    fontWeight: 500
rounded:
  chip: 8px
  button: 16px
  card: 20px
  hero: 24px
spacing:
  grid: 4px
  card-gap: 12px
  card-pad: 18px
  hero-pad: 22px
  row-min: 56px
  list-row-min: 60px
  primary-button-min: 56px
  secondary-button-min: 48px
---

<!--
Status: promoted from design-plans/gym-supreme-design-md-draft.md on feat/design-10x-gym-p2.
NOT validated: `npx @google/design.md lint` / `export --format dtcg` were not run (needs the npm registry; Stage 4B rule). Run both before relying on the token export.
Sources of truth: packages/supreme_ui/lib/src/ledger.dart (tokens), docs/design/ledger-spec.md (v2 light), lib/theme/app_theme.dart, lib/theme/supreme_theme.dart.
-->

## Overview

Gym Supreme is a local-only Android strength log: pick a lift, log sets with big thumb-sized controls, rest on a visible timer, see progress. The shared "Ledger" direction (light, warm paper, white cards, one pastel hero per screen) is common to Run, Health and Gym Supreme; Gym's accent is the pink `accent` (#DC3693, merged into `Ledger` in Stage 4B) over the `hero` pastel tile.

## Colors

One palette: `Ledger`. Stage 4B folded the old `SupremeColors` values into it; the accent is `Ledger.accent`.

- Cards are `card` on `bg` and rely on the card shadow, because white on `bg` is only 1.09:1.
- Workout-type colours (`push`, `pull`, `legs`, `core`, `engine`) are data only: chips, chart bars, body-map fills, legend dots. Never a screen or card background. A type chip is a `card2` fill, `text` label and a 10 px dot in the type colour. Do not place a `core` bar on `card2` (2.85:1).
- Pastel hero tiles carry `hero-ink` text; never put text directly on `bg` in the hero colour.
- `pb-lime` is the NEW PB colour (badge and PB card) and nothing else.
- Text on `card`: `text` 18.1, `text2` 8.19, `text3` 5.57; every text pair passes AA 4.5 (spec v2 section 1).

## Themes

Light is the only theme. No theme switch; dark was removed and stays in git history.

## Typography

Barlow Condensed (display, numerals, titles, buttons; uppercase styles need the caller to upper-case the string) and Plus Jakarta Sans (body). Tabular figures on display styles only. Only Barlow Condensed ExtraBold is bundled, so display weights below 800 draw at 800.

## Layout

4 px grid. Screen side padding 20, or 16 below 380 logical px wide. Primary buttons at least `primary-button-min`, secondary at least `secondary-button-min` (48, so the LOG chip is 48), list rows at least `list-row-min`. Goldens are 360 x 800 in default, text scale 1.3 and reduce-motion variants; a golden fails on any overflow.

## Elevation & Depth

Cards and heroes: two-layer card shadow (0 1 3 at 8 % and 0 6 16 at 4 % of `text`). No outlines on cards. Photo tiles carry a `text`-at-65 % scrim under the text.

## Shapes

Heroes 24 px, cards 20 px, buttons 16 px, chips 8 px.

## Components

Surfaces: `LedgerCard`, `SupremeHeroCard`, `BigButton`, `LedgerRise` bars, `BodyMap` (16 muscles, front and back).

## Motion

Base: 270 ms standard, 150 ms feedback, curve (0.22, 1, 0.36, 1); bars rise 500 ms, 60 ms stagger.

Rules every motion obeys:

1. One-shot. Nothing loops while a workout is being recorded.
2. Transform, opacity or paint only. No per-frame layout, no blur, no full-screen effect.
3. `MediaQuery.disableAnimationsOf(context)` true means the final state at once (or a 150 ms fade where a change must be seen). No ticker is left running.
4. Every controller is owned by a widget that disposes it; unmounting mid-motion is safe.
5. Budget: 0 janky frames at 120 Hz (8.3 ms) on a Pixel 8 Pro, profile build. Not measured for anything below.

Primitives (all in `lib/widgets/`):

| Primitive | What it does | Spec |
|---|---|---|
| `RollText` / `RollDigits` | Reps, kg, rest clock, volume: only the changed digit rolls | 200 ms, translate + fade, slots keyed from the right; a change during a roll just updates (held +/-) |
| `PressWeight` (in `BigButton`) | DONE feels weighted | press scale 0.97 on the tap spring (mass 1, stiffness 500, damping 30), overshoot on release |
| `SetRing` | The set just ticked off | ring draws once round the tile, 320 ms, 1.06 swell; paint on a 36 dp `RepaintBoundary` |
| `GlideNavBar` | Tab selection | pill glides on the tap spring by translation only; body cross-fades 120 ms; tabs still rebuild on visit |
| `ScrollCompress` | Exercise title | big title hands over to a pinned strip: opacity, scale, translate; scroll read via `ValueNotifier`, no `setState` |
| `BodyMap` ignition (`igniteOrder`, `igniteT`) | Post-workout muscles light up | sequential, hardest-worked group first (`ignitionOrderOf`), 80 ms stagger, 250 ms fade each; one `RepaintBoundary`, paint-only; driven by `BodyIgnition` (a `Reveal`: starts when seen, tap or reduce motion = final picture) |
| `CountUp` / `PbCountUp` / `BestRing` | Session volume, PB weight, PB ring | volume counts 900 ms; PB climbs 600 ms in half-kilo steps from 700 ms; one ring + one haptic at 620 ms. Ignition (250 ms delay, `igniteDuration(n)`) lands as the ring fires |
| `BoundaryMorph` (U5, flag `kExerciseBoundaryMorph`) | "What's next" title to live hero title at an exercise boundary | applied at paint time: translate + scale from the old title's rect, 270 ms, the start at most 12 dp below and 40 dp above home (the hero card below paints over it; a full cross-screen flight needs an overlay); handed over, not a `Hero` (rest and set are one screen swap); classic rest screen only (planner layout has no source); snaps with reduce motion or a card scrolled out of view; set the const to false to remove |

## Do and Don't

- Do reuse these primitives for new motion before writing another.
- Don't add looping motion, blur, or layout animation to a recording screen.
- Don't use a type colour as a background, or text on `bg` in a hero colour.

<!--
Outside DESIGN.md (conflicts omitted):
- `SupremeColors` no longer exists in lib/ (Stage 4B consolidation); `Ledger` is the only palette.
- Night Session tokens and Barlow-only RunSoloType in packages/supreme_ui are run-solo copies, ~12 refs in lib/. Omitted.
- `MotionDurations/MotionCurves` in motion.dart are mostly unused; only `LedgerMotion` and `MotionSprings.tap` are consumed.
-->
