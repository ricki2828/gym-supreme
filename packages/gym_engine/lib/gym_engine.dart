/// Pure Dart engine for Gym Supreme (no Flutter): exercise catalog, gyms and
/// kit, days-since, suggestions, the cut-1 session transitions, the session
/// snapshot codec, history stats and export. API v0: `lib/src/api.dart`.
library;

export 'src/api.dart';
export 'src/catalog.dart';
export 'src/coach/coach.dart';
export 'src/coach/nl.dart';
export 'src/coverage.dart';
export 'src/easier_next.dart';
export 'src/engine.dart';
export 'src/flex.dart';
export 'src/import.dart'
    show
        ImportCounts,
        ImportRefused,
        importMaxExportFormat,
        importMaxSchemaVersion;
export 'src/model.dart';
export 'src/next_target.dart';
export 'src/per_hand_fix.dart';
export 'src/plan_next.dart';
export 'src/plan_shape.dart';
export 'src/session.dart';
export 'src/set_format.dart';
export 'src/snapshot.dart';
export 'src/starting_weights.dart'
    show StartingWeightLift, startingWeightMaxG, startingWeightsSettingKey;
export 'src/store.dart';
export 'src/swap_fit.dart';
export 'src/summary/session_insights.dart';
export 'src/voice/voice_parse.dart';
export 'src/voice/voice_readback.dart';
export 'src/program/program.dart';
export 'src/program/program_store.dart'
    show ProgramDay, ProgramFinish, ProgramMain;
export 'src/strength/strength.dart';

/// Bumped when the Kotlin/Dart journal contract changes.
const int contractFixtureVersion = 1;
