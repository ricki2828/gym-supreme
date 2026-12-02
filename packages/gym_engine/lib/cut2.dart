/// Cut-2 features (timers, ghost, rotation, plate math), shipped dark behind
/// `Features.*` in the app. Owned by the gym2-features lane; the core engine
/// barrel (`gym_engine.dart`) stays separate.
library;

export 'src/cut2/display.dart';
export 'src/cut2/ghost.dart';
export 'src/cut2/ghost_store.dart';
export 'src/cut2/plates.dart';
export 'src/cut2/rotation.dart';
export 'src/cut2/rotation_store.dart';
export 'src/cut2/rotation_warning.dart';
export 'src/cut2/timer_session.dart';
export 'src/cut2/timers.dart';
// Programs P2: stored program state, today's plan, variant-aware history
// and ghosts.
export 'src/program/program_store.dart';
