import 'dart:collection';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'exercise_demo_model.dart';

/// Immutable display & muscle metadata for rendering an exercise form demo
/// across Form Sheet, Exercise Detail, and Swap Sheet without coupling widgets
/// directly to `gym_engine`.
class ExerciseDemoInfo {
  const ExerciseDemoInfo({
    required this.exerciseId,
    required this.name,
    required this.primary,
    required this.secondary,
    required this.cue,
    this.muscleNames = const {},
  });

  final String exerciseId;
  final String name;
  final List<String> primary;
  final List<String> secondary;
  final String cue;

  /// Optional display names keyed by taxonomy slug (e.g. `front-delts` -> `Front delts`).
  final Map<String, String> muscleNames;

  Set<String> get primarySet => Set<String>.unmodifiable(primary);
  Set<String> get secondarySet => Set<String>.unmodifiable(secondary);

  String muscleLabel(String slug) {
    final named = muscleNames[slug];
    if (named != null && named.isNotEmpty) return named;
    if (slug.isEmpty) return slug;
    final words = slug.replaceAll('-', ' ');
    return words[0].toUpperCase() + words.substring(1);
  }
}

/// Lazy per-lift loader with a bounded LRU cache and in-flight deduplication.
///
/// Never decodes all 103 exercise assets up front: each lift's JSON (~25 KB raw)
/// is loaded on demand from `assets/exercise_demos/<id>.json` and evicted LRU
/// once [maxEntries] is exceeded, keeping memory tight even while scrolling
/// through Swap Sheet candidates.
class ExerciseDemoRepository {
  ExerciseDemoRepository({this.maxEntries = 16, this.bundle})
    : assert(maxEntries > 0);

  /// Shared default app repository.
  static final ExerciseDemoRepository instance = ExerciseDemoRepository();

  final int maxEntries;
  final AssetBundle? bundle;

  final LinkedHashMap<String, ExerciseDemoClip> _cache =
      LinkedHashMap<String, ExerciseDemoClip>();
  final Map<String, Future<ExerciseDemoClip?>> _inFlight =
      <String, Future<ExerciseDemoClip?>>{};

  /// Synchronously returns a cached clip (updating LRU recency) or null.
  ExerciseDemoClip? peek(String exerciseId) {
    final hit = _cache.remove(exerciseId);
    if (hit != null) {
      _cache[exerciseId] = hit;
    }
    return hit;
  }

  /// Current number of cached clips (for diagnostics & tests).
  int get cacheLength => _cache.length;

  /// Loads `assets/exercise_demos/<exerciseId>.json` lazily with LRU caching.
  ///
  /// Returns `null` cleanly if the asset is missing or invalid (for example
  /// custom/legacy IDs not in the canonical 103 catalog) so UI surfaces degrade
  /// gracefully without throwing.
  Future<ExerciseDemoClip?> load(String exerciseId, {AssetBundle? bundle}) {
    if (exerciseId.isEmpty) return Future<ExerciseDemoClip?>.value(null);
    final cached = peek(exerciseId);
    if (cached != null) return Future<ExerciseDemoClip?>.value(cached);

    final pending = _inFlight[exerciseId];
    if (pending != null) return pending;

    final effectiveBundle = bundle ?? this.bundle ?? rootBundle;
    final future = _loadUncached(exerciseId, effectiveBundle);
    _inFlight[exerciseId] = future;
    return future.whenComplete(() {
      if (identical(_inFlight[exerciseId], future)) {
        _inFlight.remove(exerciseId);
      }
    });
  }

  Future<ExerciseDemoClip?> _loadUncached(
    String exerciseId,
    AssetBundle bundle,
  ) async {
    try {
      final clip = await ExerciseDemoClip.loadAsset(
        'assets/exercise_demos/$exerciseId.json',
        bundle: bundle,
      );
      _put(exerciseId, clip);
      return clip;
    } on Object {
      return null;
    }
  }

  void _put(String exerciseId, ExerciseDemoClip clip) {
    _cache.remove(exerciseId);
    _cache[exerciseId] = clip;
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// Clears cached clips (useful in tests or low-memory pressure handlers).
  void clear() {
    _cache.clear();
    _inFlight.clear();
  }
}
