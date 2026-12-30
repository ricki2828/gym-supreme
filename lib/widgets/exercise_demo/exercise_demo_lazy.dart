import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import 'exercise_demo_model.dart';
import 'exercise_demo_painter.dart';
import 'exercise_demo_player.dart';
import 'exercise_demo_repository.dart';

/// Lazily loads a single exercise's vector clip via [ExerciseDemoRepository]
/// and renders [ExerciseDemoPlayer] with safe unmount/switch cancellation.
///
/// For compact list rows (e.g., Swap Sheet thumbnails), set [staticAtPeak] to
/// `true` so zero animation tickers run while scrolling.
class LazyExerciseDemoPlayer extends StatefulWidget {
  const LazyExerciseDemoPlayer({
    super.key,
    required this.info,
    this.size = 240,
    this.playing = true,
    this.staticAtPeak = false,
    this.showProgressBar = true,
    this.backgroundColor = ExerciseDemoPalette.canvas,
    this.borderRadius = 16,
    this.onAvailable,
    this.repository,
    this.assetBundle,
  });

  final ExerciseDemoInfo info;
  final double size;
  final bool playing;
  final bool staticAtPeak;
  final bool showProgressBar;
  final Color backgroundColor;
  final double borderRadius;

  /// Told once a load ends: false when this lift has no usable demo, so the
  /// host can hide its play control.
  final ValueChanged<bool>? onAvailable;
  final ExerciseDemoRepository? repository;
  final AssetBundle? assetBundle;

  @override
  State<LazyExerciseDemoPlayer> createState() => _LazyExerciseDemoPlayerState();
}

class _LazyExerciseDemoPlayerState extends State<LazyExerciseDemoPlayer> {
  ExerciseDemoClip? _clip;
  bool _loading = true;
  int _loadGen = 0;

  ExerciseDemoRepository get _repo =>
      widget.repository ?? ExerciseDemoRepository.instance;

  @override
  void initState() {
    super.initState();
    _syncLoad();
  }

  @override
  void didUpdateWidget(LazyExerciseDemoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.info.exerciseId != widget.info.exerciseId ||
        oldWidget.repository != widget.repository ||
        oldWidget.assetBundle != widget.assetBundle) {
      _syncLoad();
    }
  }

  @override
  void dispose() {
    // Invalidate any pending load callback so disposed widgets never touch state.
    _loadGen++;
    super.dispose();
  }

  void _syncLoad() {
    final id = widget.info.exerciseId;
    final cached = _repo.peek(id);
    if (cached != null) {
      final gen = ++_loadGen;
      _clip = cached;
      _loading = false;
      if (widget.onAvailable != null) {
        // After the frame: the host may call setState, and this runs in build.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && gen == _loadGen) widget.onAvailable?.call(true);
        });
      }
      return;
    }

    final gen = ++_loadGen;
    _clip = null;
    _loading = true;
    unawaited(_fetch(id, gen));
  }

  Future<void> _fetch(String id, int gen) async {
    final loaded = await _repo.load(id, bundle: widget.assetBundle);
    if (!mounted || gen != _loadGen) return;
    setState(() {
      _clip = loaded;
      _loading = false;
    });
    widget.onAvailable?.call(loaded != null);
  }

  @override
  Widget build(BuildContext context) {
    final clip = _clip;
    final radius = BorderRadius.circular(widget.borderRadius);
    if (clip == null) {
      return ClipRRect(
        borderRadius: radius,
        child: Container(
          width: widget.size,
          height: widget.size,
          color: widget.backgroundColor,
          alignment: Alignment.center,
          child: _loading
              ? SizedBox(
                  width: (widget.size * 0.16).clamp(14.0, 24.0),
                  height: (widget.size * 0.16).clamp(14.0, 24.0),
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Ledger.text3,
                  ),
                )
              : Semantics(
                  label: 'No demo for ${widget.info.name}',
                  excludeSemantics: true,
                  child: widget.size < 140
                      ? LaneIcon(
                          LaneIcons.help,
                          size: (widget.size * 0.32).clamp(18.0, 36.0),
                          color: Ledger.text3,
                        )
                      : Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'No demo for this lift',
                            textAlign: TextAlign.center,
                            style: LedgerType.caption(Ledger.text3),
                          ),
                        ),
                ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: ExerciseDemoPlayer(
        clip: clip,
        primary: widget.info.primarySet,
        secondary: widget.info.secondarySet,
        size: widget.size,
        staticPhase: widget.staticAtPeak ? clip.peakPhase : null,
        playing: widget.staticAtPeak ? false : widget.playing,
        showProgressBar: widget.staticAtPeak ? false : widget.showProgressBar,
        backgroundColor: widget.backgroundColor,
        semanticLabel: '${widget.info.name} exercise form demonstration',
      ),
    );
  }
}
