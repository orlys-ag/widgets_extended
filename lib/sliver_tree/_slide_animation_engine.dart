/// Internal: FLIP slide engine for [TreeController].
///
/// Owns every piece of slide state: the per-nid slide map, the active-set
/// working list, the extent-debt terms, the shared [Ticker] driving
/// progress, and the lifecycle. The controller holds a single instance and
/// exposes thin delegators for the public surface
/// ([TreeController.animateSlideFromOffsets],
/// [TreeController.getSlideDelta], etc.).
///
/// A slide's delta moves a row only in paint: it does not change layout,
/// sticky geometry, or extent animations. The one value the engine holds
/// that drives layout is the extent debt: when a move joins rows to the
/// visible order or takes rows out of it, or gives a row it keeps visible
/// a new measured height, the render host that consumed the move adds a
/// term that eases that change of the rows' total on the move's own clock
/// ([installExtentDebt]), and the host reports its rows'
/// total plus its terms. The engine fires its [onTick] callback (typically
/// `TreeController._notifyAnimationListeners`) on every tick, so the
/// sliver element repaints for a slide tick and lays out while a term
/// runs.
///
/// Why a raw [Ticker] and not an [AnimationController]: a ticker's
/// callbacks fire exclusively from the scheduler's transient-callbacks
/// phase (next vsync after [Ticker.start]). This means
/// [animateFromOffsets] can be invoked from inside
/// [RenderObject.performLayout]: the listener chain reaches the sliver
/// element's `_onAnimationTick` only from the next vsync, when
/// `markNeedsLayout`/`markNeedsPaint` are legal. An [AnimationController]
/// fires listeners synchronously from its `value=` setter, so starting it
/// mid-layout would trip `_debugCanPerformMutations`.
///
/// Per-direction timing: each slide (`_Slide`) eases its vertical and its
/// sideways delta to zero on a clock of its own (`_DeltaClock`): a start
/// delta, the [Ticker.elapsed] value it started at, a duration and a
/// curve. A batch restarts a direction's clock only when it moves that
/// direction's target, so a move that changes one direction leaves the
/// other on its course. The shared ticker runs continuously while any
/// slide or extent-debt term is active and is NOT reset per-batch; each
/// clock's progress in `_onSlideTick` derives from
/// `(elapsed - clock.startElapsed) / clock.duration`. This lets concurrent
/// slides with different durations progress at their own rates, and lets
/// slides marked `_Slide.preserveProgressOnRebatch` continue uninterrupted
/// across un-touching batches (the render layer marks every slide it
/// installs, composes or re-aims, and the slides of active edge ghosts and
/// exit-phantom anchors). An extent-debt term eases on the same kind of
/// clock.
///
/// Not exported from the package barrel; used only by [TreeController].
library;

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show Curve;

import '_node_id_registry.dart';

/// FLIP slide engine and extent-debt clock. See the library doc for the
/// timing model.
///
/// Two protocols here are load-bearing and easy to break. The SETTLE
/// protocol in [_onSlideTick] notifies with deltas at exactly 0 BEFORE
/// removing completed entries, then notifies once more after cleanup so
/// listeners can observe the active-to-idle transition. And COMPOSITION
/// retargets an entry in place, which is why completion cleanup checks
/// `_Slide.installStamp` as well as identity: a listener may have
/// composed onto the very entry that just completed.
class SlideAnimationEngine<TKey> {
  SlideAnimationEngine({
    required TickerProvider vsync,
    required NodeIdRegistry<TKey> nids,
    required VoidCallback onTick,
    required bool Function(int nid) endsWithVertical,
  }) : _vsync = vsync,
       _nids = nids,
       _onTick = onTick,
       _endsWithVertical = endsWithVertical;

  final TickerProvider _vsync;
  final NodeIdRegistry<TKey> _nids;
  final VoidCallback _onTick;

  /// Whether the slide of the row [nid] ends on the tick its vertical clock
  /// completes while its sideways clock still runs, the sideways delta
  /// snapped to 0. Asked only on such a tick; true when every tree draws
  /// the row past a viewport edge by then, where the sideways remainder
  /// would move nothing drawn.
  final bool Function(int nid) _endsWithVertical;

  // Active slide map: a list indexed by nid, null when
  // the node is not currently sliding. Size grows in lockstep with
  // [TreeController]'s nidCapacity via [resizeForCapacity].
  List<_Slide?> _slideByNid = <_Slide?>[];

  /// Live "set of nids that have a non-null _slideByNid slot."
  ///
  /// Used by `_onSlideTick`, `maxAbsDelta`, the re-baseline branch, and
  /// `_clearAllSlidesInternal` for iteration. For typical slide counts
  /// (5-50) the hash-set iteration is fast and the storage is bounded
  /// by the active count rather than nidCapacity. Per-row "is sliding?"
  /// checks are answered by reading `_slideByNid[nid]` directly (also
  /// O(1) and yields the value, not just presence), so no separate
  /// membership structure is needed.
  final Set<int> _activeSlideNids = <int>{};

  /// Count of active slide entries whose sideways clock has a non-zero
  /// start, meaning entries that may paint with a sideways delta.
  /// Maintained by every path that writes a sideways start
  /// ([_restartSideways]) or drops an entry, so the render layer can skip
  /// per-row X-axis processing when this is 0 (the overwhelmingly common
  /// case since X deltas only arise from depth-changing reparents).
  ///
  /// Invariant: equals the number of entries in `_slideByNid` whose
  /// `x.start != 0`. A sideways delta eases toward 0 without crossing it,
  /// so a non-zero start covers every frame of the sideways motion.
  int _xActiveCount = 0;

  Ticker? _ticker;

  /// Last [Duration] passed to [_onSlideTick]. Updated on every tick so
  /// install/composition/re-baseline paths can read the most recent
  /// ticker elapsed value when starting a clock (`_DeltaClock.startElapsed`)
  /// (the [Ticker] class does not expose `elapsed` between callbacks,
  /// so we mirror it manually).
  ///
  /// Reset to [Duration.zero] when the ticker is created or restarted
  /// after a fully-settled period. See [animateFromOffsets].
  Duration _lastTickElapsed = Duration.zero;

  /// The running extent-debt terms, each tagged with the render host
  /// that installed it. A term ends after its duration; [_onSlideTick]
  /// removes it after the notify of its completing tick.
  final List<_ExtentDebtTerm> _debtTerms = <_ExtentDebtTerm>[];

  // ──────────────────────────────────────────────────────────────────────
  // PUBLIC READ API (consumed by render layer via controller delegators)
  // ──────────────────────────────────────────────────────────────────────

  /// Whether any slide is currently installed, animating or settled but
  /// not yet cleaned up. Composed into `TreeController.hasActiveSlides`.
  bool get hasActive => _activeSlideNids.isNotEmpty;

  /// The nids that hold a slide entry: the active set itself, no copy.
  /// A caller must not mutate the engine while iterating it.
  Iterable<int> get activeNids => _activeSlideNids;

  /// Whether any extent-debt term runs, whichever host installed it.
  bool get hasActiveExtentDebt => _debtTerms.isNotEmpty;

  /// Whether a term [host] installed runs, including on the tick that
  /// eases it to 0, before its cleanup drops it.
  bool hasExtentDebtFor(Object host) {
    for (var i = 0; i < _debtTerms.length; i++) {
      if (identical(_debtTerms[i].host, host)) {
        return true;
      }
    }
    return false;
  }

  /// The sum of the current values of the terms [host] installed, a
  /// main-axis length in sliver scroll space; 0.0 when none runs.
  double extentDebtOf(Object host) {
    var debt = 0.0;
    // Indexed: every layout of every host calls this.
    for (var i = 0; i < _debtTerms.length; i++) {
      final term = _debtTerms[i];
      if (identical(term.host, host)) {
        debt += term.clock.current;
      }
    }
    return debt;
  }

  /// Whether any active slide entry has a sideways delta to ease
  /// (`x.start != 0`). Lets render-layer hot paths skip per-row X-axis
  /// reads when no X-axis work is in flight.
  bool get hasActiveX => _xActiveCount > 0;

  /// Maximum |y.current| across every active slide entry, or 0.0 when
  /// no slides are active.
  double get maxAbsDelta {
    if (!hasActive) return 0.0;
    double m = 0.0;
    for (final nid in _activeSlideNids) {
      final d = _slideByNid[nid]!.y.current.abs();
      if (d > m) m = d;
    }
    return m;
  }

  /// Slide delta for the live [nid], or 0.0 if not currently sliding.
  /// Caller must guarantee [nid] is within range.
  double deltaForNid(int nid) {
    final slide = _slideByNid[nid];
    return slide == null ? 0.0 : slide.y.current;
  }

  /// Slide delta for [key], or 0.0 if not currently sliding (or not
  /// registered).
  double deltaForKey(TKey key) {
    final nid = _nids[key];
    if (nid == null || nid >= _slideByNid.length) return 0.0;
    final slide = _slideByNid[nid];
    return slide == null ? 0.0 : slide.y.current;
  }

  /// X-axis (cross-axis indent) slide delta for the live [nid], or 0.0 if
  /// not currently sliding. Caller must guarantee [nid] is within range.
  double deltaXForNid(int nid) {
    final slide = _slideByNid[nid];
    return slide == null ? 0.0 : slide.x.current;
  }

  /// X-axis slide delta for [key], or 0.0 if not currently sliding (or
  /// not registered).
  double deltaXForKey(TKey key) {
    final nid = _nids[key];
    if (nid == null || nid >= _slideByNid.length) return 0.0;
    final slide = _slideByNid[nid];
    return slide == null ? 0.0 : slide.x.current;
  }

  /// The slides running now, each with its deltas, or null when none runs.
  SlideCapture? capture() {
    if (!hasActive) {
      return null;
    }
    final slides = <_CapturedSlide>[];
    for (final nid in _activeSlideNids) {
      final slide = _slideByNid[nid]!;
      slides.add((
        nid: nid,
        slide: slide,
        stamp: slide.installStamp,
        delta: slide.y.current,
        deltaX: slide.x.current,
      ));
    }
    return SlideCapture._(slides);
  }

  /// Calls [onAdvanced] with each nid of [capture] whose slide only the
  /// ticker has moved since, its deltas differing from those [capture]
  /// holds: the nid holds the slide it held then, which no composition or
  /// re-base has restarted, or holds none because that slide completed and
  /// the tick's cleanup removed it. A slide cancelled or replaced since is
  /// left out.
  void forEachAdvancedSince(
    SlideCapture capture,
    void Function(int nid) onAdvanced,
  ) {
    for (final captured in capture._slides) {
      final nid = captured.nid;
      final then = captured.slide;
      if (nid >= _slideByNid.length || then.installStamp != captured.stamp) {
        continue;
      }
      final now = _slideByNid[nid];
      if (now == null) {
        // Cleanup leaves a completed slide at progress 1; a cancellation
        // leaves it where it stood.
        if (then.isComplete) {
          onAdvanced(nid);
        }
        continue;
      }
      if (!identical(now, then)) {
        continue;
      }
      if (now.y.current == captured.delta && now.x.current == captured.deltaX) {
        continue;
      }
      onAdvanced(nid);
    }
  }

  // ──────────────────────────────────────────────────────────────────────
  // ANIMATE
  // ──────────────────────────────────────────────────────────────────────

  /// Installs FLIP slides for every node whose offset changed between
  /// [priorOffsets] and [currentOffsets]. See
  /// [TreeController.animateSlideFromOffsets] for the full contract.
  ///
  /// [structuralAnimationsDisabled] = the calling family's spec is
  /// zeroed (`reorderSlide` for this public path; the drop-settle
  /// channel passes its own family's flag), passed in so the engine never
  /// reaches back into the controller for it. An explicit zero [duration]
  /// is treated the same way. DISABLED-MODE SPLIT: either gate means this
  /// call CREATES no motion, so nothing fresh installs, but existing
  /// entries are NOT destroyed: entries
  /// whose bases this batch moved are re-based on their OWN
  /// duration/curve so they continue seamlessly. Stopping existing
  /// motion is an explicit transition event ([purgeActive]), never a
  /// side effect of another family's install call.
  void animateFromOffsets(
    Map<TKey, ({double y, double x})> priorOffsets,
    Map<TKey, ({double y, double x})> currentOffsets, {
    required Duration duration,
    required Curve curve,
    required bool structuralAnimationsDisabled,
    double maxSlideDistance = double.infinity,
  }) {
    if (structuralAnimationsDisabled || duration == Duration.zero) {
      // Disabled-mode split: refuse fresh installs; re-base survivors.
      // O(1) on the dominant no-actives path (`.disabled` configs).
      if (!hasActive) {
        return;
      }
      if (_ticker == null || !_ticker!.isActive) {
        _lastTickElapsed = Duration.zero;
      }
      // Iterate ACTIVES (a handful), not the maps (every visible row).
      // Copy: _clearSlide mutates the set mid-iteration.
      final touched = <int>{};
      for (final nid in _activeSlideNids.toList()) {
        final entry = _slideByNid[nid]!;
        final key = _nids.keyOfUnchecked(nid);
        final current = currentOffsets[key];
        final prior = priorOffsets[key];
        if (current == null || prior == null) {
          continue; // Absent from this batch: re-baselined below.
        }
        final rawDeltaY = prior.y - current.y;
        final rawDeltaX = prior.x - current.x;
        final composedY = entry.y.current + rawDeltaY;
        final composedX = entry.x.current + rawDeltaX;
        if (composedY.abs() > maxSlideDistance) {
          _clearSlide(key);
          continue;
        }
        if (composedY == 0.0 && composedX == 0.0) {
          _clearSlide(key); // Painted where it belongs: no slide left.
          continue;
        }
        if (rawDeltaY == 0.0 && rawDeltaX == 0.0) {
          // No-op for this entry: the un-touched branch below is the
          // only authority over its clock (mirrors the enabled path's
          // no-op composition rule).
          continue;
        }
        // As in the enabled path, only a direction this batch moves
        // restarts. A restarted clock KEEPS its duration and curve, since
        // the staged timing belongs to the fresh installs this branch
        // refuses; directions restarted together share the vertical
        // clock's, so the row slides in a straight line, as directions
        // restarted together on the enabled path do.
        if (rawDeltaY != 0.0) {
          entry.y.restart(composedY, _lastTickElapsed);
        }
        if (rawDeltaX != 0.0) {
          final both = rawDeltaY != 0.0;
          _restartSideways(
            entry,
            composedX,
            _lastTickElapsed,
            duration: both ? entry.y.duration : null,
            curve: both ? entry.y.curve : null,
          );
        }
        entry.preserveProgressOnRebatch = false;
        entry.installStamp++;
        touched.add(nid);
      }
      _rebaselineUntouched(touched);
      // "hasActive implies ticker active" holds at every stop site, and
      // this branch only mutates pre-existing actives, so ensure-start keeps
      // the invariant locally enforced WITHOUT threading the enabled
      // tail's `installed == 0` early-return (which always fires here).
      final ticker = _ticker ??= _vsync.createTicker(_onSlideTick);
      if (!ticker.isActive) ticker.start();
      return;
    }

    // If the ticker isn't currently running, reset our mirror of its
    // elapsed value to 0 BEFORE the install loop reads it. The ticker's
    // internal elapsed restarts from 0 on the next [Ticker.start] call,
    // and we want new slides installed in this batch to capture
    // `startElapsed = 0` so the first post-install tick computes
    // progress as `vsync_delta / duration` (not negative).
    if (_ticker == null || !_ticker!.isActive) {
      _lastTickElapsed = Duration.zero;
    }

    int installed = 0;
    final touched = <int>{};
    for (final entry in currentOffsets.entries) {
      final key = entry.key;
      final current = entry.value;
      final prior = priorOffsets[key];
      if (prior == null) continue;
      final rawDeltaY = prior.y - current.y;
      final rawDeltaX = prior.x - current.x;
      final existing = _slideAt(key);

      // Distance gate: applied to the COMPOSED Y delta. When existing is
      // null, composedY == rawDeltaY (subset of the same check). On
      // exceed: drop any in-flight entry, install nothing, row paints at
      // new structural position. The visual jump is bounded by
      // |existing.y.current|, which was itself within maxSlideDistance.
      final composedY = (existing?.y.current ?? 0.0) + rawDeltaY;
      if (composedY.abs() > maxSlideDistance) {
        if (existing != null) {
          _clearSlide(key);
          // Removing a touched entry mid-iteration is fine: touched is
          // populated only on install or compose.
        }
        continue;
      }

      if (existing == null) {
        if (rawDeltaY == 0.0 && rawDeltaX == 0.0) continue;
        _setSlide(
          key,
          _Slide(
            deltaY: rawDeltaY,
            deltaX: rawDeltaX,
            startElapsed: _lastTickElapsed,
            duration: duration,
            curve: curve,
          ),
        );
        if (rawDeltaX != 0.0) _xActiveCount++;
        final nid = _nids[key];
        if (nid != null) touched.add(nid);
        installed++;
      } else {
        // Composition: preserve currently rendered visual position as the
        // new starting delta so the slide continues seamlessly.
        final composedX = existing.x.current + rawDeltaX;
        if (composedY == 0.0 && composedX == 0.0) {
          _clearSlide(key); // handles _xActiveCount decrement internally
          continue;
        }
        // No-op composition: this batch reports the row's painted
        // position as identical in the baseline and current snapshots
        // (rawDeltaY == 0 && rawDeltaX == 0), so the existing trajectory
        // is still valid. Animating from the current deltas toward 0 reaches
        // the same structural target either way.
        //
        // Resetting the clock here instead would STARVE the slide under a
        // rapid burst of batches that keep including this row without
        // moving it. Each reset restarts the animation from a
        // delta that has already ticked down, so per-frame motion
        // shrinks toward sub-pixel and the row reads as frozen until the
        // burst stops and one full duration finally runs uninterrupted.
        //
        // Treat the entry as UN-TOUCHED by this batch: it stays in
        // `_activeSlideNids`, so the re-baseline branch below is the sole
        // authority over its clock. That branch honors
        // `preserveProgressOnRebatch`, so a slide already carrying the
        // flag keeps ticking on its original install clock. `installed`
        // is not incremented, because nothing was installed or composed.
        if (rawDeltaY == 0.0 && rawDeltaX == 0.0) {
          continue;
        }
        // A direction restarts only when this batch moves its target:
        // the other keeps its clock, so a move that changes one direction
        // of a sliding row leaves the other on its course.
        //
        // Adapt the slide's effective duration so per-frame motion stays
        // perceptible. Under rapid cascaded `moveNode(animate: true)`,
        // each batch re-composes the row with a new
        // `composedY = y.current + rawDeltaY`. When the existing
        // `y.current` and the batch's `rawDeltaY` partially cancel,
        // which is common under random reparenting, `composedY` shrinks
        // relative to the original `rawDeltaY`. Applying the caller's
        // duration unchanged then spreads that small delta over the
        // full time, so per-frame motion drops below a pixel and the row
        // reads as not animating, even though the slide is active and
        // does settle correctly.
        //
        // Clamping keeps per-tick motion at [_minPxPerTick] or better: a
        // small composedY settles faster, as a brief but visible move,
        // while a large composedY keeps the caller's duration. Neither
        // case jumps, since `composedY` is still the start delta; only
        // the time it animates over changes.
        //
        // The microseconds-per-pixel ratio assumes 60Hz, so a
        // higher-refresh display over-shortens slightly. That errs toward
        // more visible motion, which is the safe direction. Directions
        // restarted together share the adapted duration, so the row moves
        // along a straight line as a fresh install does.
        final adapted = _adaptDurationToVisibleMotion(
          duration,
          composedY: rawDeltaY == 0.0 ? 0.0 : composedY,
          composedX: rawDeltaX == 0.0 ? 0.0 : composedX,
        );
        if (rawDeltaY != 0.0) {
          existing.y.restart(
            composedY,
            _lastTickElapsed,
            duration: adapted,
            curve: curve,
          );
        }
        if (rawDeltaX != 0.0) {
          _restartSideways(
            existing,
            composedX,
            _lastTickElapsed,
            duration: adapted,
            curve: curve,
          );
        }
        // Composition creates a fresh slide semantically; reset the
        // preserve flag. Render layer re-marks via syncPreserveProgressFlags
        // for slides that are still ghosts after the batch.
        existing.preserveProgressOnRebatch = false;
        // Mark the in-place retarget so a completion cleanup collected
        // BEFORE this composition (same tick) cannot mistake the fresh
        // slide for the entry that completed.
        existing.installStamp++;
        final nid = _nids[key];
        if (nid != null) touched.add(nid);
        installed++;
      }
    }

    _rebaselineUntouched(touched);

    if (!hasActive) {
      if (_debtTerms.isEmpty) {
        _ticker?.stop();
      }
      return;
    }
    if (installed == 0) return;

    // Ticker runs continuously while any slide is active; each clock's
    // progress derives from `(elapsed - clock.startElapsed)
    // / clock.duration`. Starting an already-active ticker is a
    // no-op. Per the class docstring: [Ticker.start] does NOT fire
    // callbacks synchronously, so this is safe inside
    // [RenderObject.performLayout]. `_lastTickElapsed` was already reset
    // above for fresh-ticker batches.
    final ticker = _ticker ??= _vsync.createTicker(_onSlideTick);
    if (!ticker.isActive) ticker.start();
  }

  /// Sets the start delta of each nid in [startDeltaByNid] to the given Y
  /// delta, for a layout that learns, after the install, where the rows
  /// it slid really stand. X deltas are left as they are.
  ///
  /// - An entry whose delta is within 0.01 of the given one is left
  ///   alone, clock included.
  /// - Otherwise an entry's vertical start and current delta become the
  ///   given delta. An entry whose vertical clock did not start on this
  ///   frame (`progress != 0` or `startElapsed != _lastTickElapsed`)
  ///   keeps its duration and curve but restarts that clock and bumps its
  ///   `installStamp`, as composition does; one started this frame keeps
  ///   its clock. The sideways clock is left as it is.
  /// - An entry left with a Y delta of 0.01 or less and no sideways
  ///   motion left is cleared, as composition clears a zero.
  /// - A nid with no entry gets one, on [duration] and [curve], only when
  ///   its delta exceeds 0.01 in magnitude and neither
  ///   [structuralAnimationsDisabled] is set nor [duration] is zero, the
  ///   install rules of [animateFromOffsets].
  ///
  /// Entries not named in [startDeltaByNid] keep their clocks.
  void rebaseStartDeltas(
    Map<int, double> startDeltaByNid, {
    required Duration duration,
    required Curve curve,
    required bool structuralAnimationsDisabled,
  }) {
    if (startDeltaByNid.isEmpty) {
      return;
    }
    if (_ticker == null || !_ticker!.isActive) {
      _lastTickElapsed = Duration.zero;
    }
    final mayInstall =
        !structuralAnimationsDisabled && duration != Duration.zero;
    var installed = false;
    for (final MapEntry(key: nid, value: delta) in startDeltaByNid.entries) {
      if (nid < 0 || nid >= _slideByNid.length) {
        continue;
      }
      final existing = _slideByNid[nid];
      if (existing == null) {
        if (!mayInstall || delta.abs() <= _kRebaseEpsilon) {
          continue;
        }
        _slideByNid[nid] = _Slide(
          deltaY: delta,
          deltaX: 0.0,
          startElapsed: _lastTickElapsed,
          duration: duration,
          curve: curve,
        );
        _activeSlideNids.add(nid);
        installed = true;
        continue;
      }
      if ((existing.y.current - delta).abs() <= _kRebaseEpsilon) {
        continue;
      }
      if (delta.abs() <= _kRebaseEpsilon && existing.x.isDone) {
        _removeAt(nid);
        continue;
      }
      final y = existing.y;
      if (y.progress != 0.0 || y.startElapsed != _lastTickElapsed) {
        y.restart(delta, _lastTickElapsed);
        existing.installStamp++;
      } else {
        y.start = delta;
        y.current = delta;
      }
      installed = true;
    }
    if (!hasActive) {
      if (_debtTerms.isEmpty) {
        _ticker?.stop();
      }
      return;
    }
    if (!installed) {
      return;
    }
    final ticker = _ticker ??= _vsync.createTicker(_onSlideTick);
    if (!ticker.isActive) ticker.start();
  }

  /// The largest Y delta [rebaseStartDeltas] treats as no delta at all,
  /// and the largest debt [installExtentDebt] does.
  static const double _kRebaseEpsilon = 0.01;

  /// Adds a term of [debt] for [host]: a main-axis length in sliver scroll
  /// space whose value is `debt * (1 - curve(p))` at progress `p` of
  /// [duration] on this engine's ticker, the progress model every slide
  /// uses. The term starts at the latest tick, so a term installed in the
  /// layout that installs slides runs on their clock.
  ///
  /// Adds nothing when [structuralAnimationsDisabled] is set or
  /// [duration] is zero, the disabled-mode split of
  /// [animateFromOffsets], or when `|debt|` is 0.01 or less. Running terms
  /// keep their clocks either way: each batch's change eases on its own.
  void installExtentDebt(
    Object host,
    double debt, {
    required Duration duration,
    required Curve curve,
    required bool structuralAnimationsDisabled,
  }) {
    if (structuralAnimationsDisabled || duration == Duration.zero) {
      return;
    }
    if (debt.abs() <= _kRebaseEpsilon) {
      return;
    }
    if (_ticker == null || !_ticker!.isActive) {
      _lastTickElapsed = Duration.zero;
    }
    _debtTerms.add(
      _ExtentDebtTerm(
        host: host,
        clock: _DeltaClock(
          debt,
          startElapsed: _lastTickElapsed,
          duration: duration,
          curve: curve,
        ),
      ),
    );
    final ticker = _ticker ??= _vsync.createTicker(_onSlideTick);
    if (!ticker.isActive) ticker.start();
  }

  /// Drops the terms [host] installed and stops the ticker when no slide
  /// or term is left. Returns at once when [host] holds no term, so a
  /// call after [dispose] touches nothing.
  void clearExtentDebt(Object host) {
    var holds = false;
    for (final term in _debtTerms) {
      if (identical(term.host, host)) {
        holds = true;
        break;
      }
    }
    if (!holds) {
      return;
    }
    _debtTerms.removeWhere((term) {
      return identical(term.host, host);
    });
    if (!hasActive && _debtTerms.isEmpty) {
      _ticker?.stop();
    }
  }

  /// Tick handler. Each clock advances by [_DeltaClock.advance], so slides
  /// installed in different batches with different durations, and the two
  /// directions of one slide, progress at their own rates. A slide
  /// completes when both its clocks have.
  ///
  /// The final zero-delta paint is guaranteed by three rules together:
  ///
  /// 1. A clock's delta is set to exactly 0.0 on completion so the
  ///    post-tick paint matches structural layout pixel-exactly.
  /// 2. `_onTick` (the animation listener channel) fires BEFORE any
  ///    completed entries are removed from `_slideByNid`. The sliver
  ///    element's `_onAnimationTick` schedules the repaint, or the layout
  ///    while an extent-debt term runs, and that pass reads
  ///    `deltaForNid(nid) == 0.0`.
  /// 3. Per-slide cleanup runs AFTER `_onTick`, and is reference-safe: it
  ///    clears the slot if it still holds the same entry that completed
  ///    (an `_onTick` listener may have re-installed a new slide on the
  ///    same nid via composition).
  ///
  /// Extent-debt terms follow the same protocol: a completing term is 0
  /// at the notify and removed after it, and the ticker stops, with the
  /// post-cleanup notify, only once slides and terms are all idle.
  void _onSlideTick(Duration elapsed) {
    _lastTickElapsed = elapsed;
    if (!hasActive && _debtTerms.isEmpty) {
      _ticker?.stop();
      return;
    }
    final completedEntries = <(int, _Slide, int)>[];
    bool anyStillActive = false;
    for (final nid in _activeSlideNids) {
      final entry = _slideByNid[nid]!;
      final yDone = entry.y.advance(elapsed);
      var xDone = entry.x.advance(elapsed);
      if (yDone && !xDone && _endsWithVertical(nid)) {
        entry.x.finish();
        xDone = true;
      }
      if (yDone && xDone) {
        completedEntries.add((nid, entry, entry.installStamp));
      } else {
        anyStillActive = true;
      }
    }
    List<_ExtentDebtTerm>? completedTerms;
    for (final term in _debtTerms) {
      if (term.clock.advance(elapsed)) {
        (completedTerms ??= <_ExtentDebtTerm>[]).add(term);
      } else {
        anyStillActive = true;
      }
    }

    _onTick();

    if (completedTerms != null) {
      for (final term in completedTerms) {
        _debtTerms.remove(term);
      }
    }

    // Reference-safe cleanup AFTER paint scheduling. Only clear the slot
    // if it still holds the entry that completed: an `_onTick` listener
    // may have re-installed a new slide on the same nid (identity check)
    // or COMPOSED onto the completed entry, which mutates it in place
    // (the stamp check; identity alone would delete the freshly
    // retargeted slide).
    for (final (nid, originalEntry, stamp) in completedEntries) {
      final current = _slideByNid[nid];
      if (!identical(current, originalEntry)) continue;
      if (originalEntry.installStamp != stamp) continue;
      if (originalEntry.x.start != 0.0) _xActiveCount--;
      _slideByNid[nid] = null;
      _activeSlideNids.remove(nid);
    }

    if (!anyStillActive && _activeSlideNids.isEmpty && _debtTerms.isEmpty) {
      _ticker?.stop();
      // Post-cleanup settle notify: the notify above fired with
      // `hasActive` still true (the documented zero-delta-paint
      // contract), and the ticker stops here. With no further tick, a
      // listener routing slide-only ticks to paint could never observe
      // the active-to-idle transition that must trigger the
      // one layout pass where Step 0a/0b ghost pruning runs. Fire once
      // more now that the map is clear so the transition is observable.
      _onTick();
    }
  }

  // ──────────────────────────────────────────────────────────────────────
  // CAPACITY / LIFECYCLE
  // ──────────────────────────────────────────────────────────────────────

  /// Grows the per-nid slide array to match [nidCapacity]. Called by
  /// [TreeController._onStoreCapacityGrew] in lockstep with every other
  /// per-nid array. New slots default to null (not sliding).
  void resizeForCapacity(int nidCapacity) {
    if (nidCapacity <= _slideByNid.length) return;
    final grown = List<_Slide?>.filled(nidCapacity, null);
    for (int i = 0; i < _slideByNid.length; i++) {
      grown[i] = _slideByNid[i];
    }
    _slideByNid = grown;
  }

  /// Defensive slot reset for the nid adopt and release paths.
  /// Bounds-checked because those can run before [resizeForCapacity] has
  /// grown this engine's array to cover [nid].
  void clearForNid(int nid) {
    if (nid < 0 || nid >= _slideByNid.length) return;
    if (_slideByNid[nid] != null) {
      _removeAt(nid);
    }
  }

  /// Cancels the slide for [key], if any. Tolerant of unregistered keys.
  /// Used by `_cancelAnimationStateForSubtree` during reparenting.
  void cancelForKey(TKey key) {
    _clearSlide(key);
  }

  /// Sets `_Slide.preserveProgressOnRebatch` = true on the slide entry
  /// for [key]. Tolerant of unregistered keys and inactive slides
  /// (no-op).
  ///
  /// Only ever sets the flag: the engine clears it implicitly when
  /// the slide entry is destroyed (settles, cancelled, or replaced via
  /// composition). The render layer should never need to clear explicitly.
  void markPreserveProgress(TKey key) {
    final nid = _nids[key];
    if (nid == null || nid >= _slideByNid.length) return;
    final entry = _slideByNid[nid];
    if (entry == null) return;
    entry.preserveProgressOnRebatch = true;
  }

  /// Capacity-preserving purge of every active slide and extent-debt
  /// term: entries cleared and the ticker STOPPED, not disposed, so the
  /// next install restarts it.
  ///
  /// The controller calls this on the style transition meaning "stop
  /// slide motion now", which is `reorderSlide` being zeroed. That is the
  /// other half of the disabled-mode split: a zero family refuses NEW
  /// motion at install time, while stopping EXISTING motion is this
  /// explicit event. Unlike [clearAll] this is safe mid-lifecycle, since
  /// `_slideByNid` keeps its capacity and later installs cannot
  /// range-error.
  void purgeActive() {
    if (hasActive) {
      _clearAllSlidesInternal();
    }
    _debtTerms.clear();
    _ticker?.stop();
  }

  /// Resets every slide-related field back to its initial state and
  /// disposes the ticker. Called from `TreeController._clear` (and
  /// indirectly from `dispose`). The next [animateFromOffsets] call
  /// recreates the ticker via the existing `_ticker ??= ...` pattern.
  /// NOT safe mid-lifecycle, since it drops `_slideByNid` capacity; use
  /// [purgeActive] for that.
  void clearAll() {
    _ticker?.dispose();
    _ticker = null;
    _slideByNid = <_Slide?>[];
    _activeSlideNids.clear();
    _xActiveCount = 0;
    _debtTerms.clear();
  }

  /// Terminal teardown. Identical to [clearAll], which already disposes
  /// the ticker, and kept as its own entry point so every engine tears
  /// down through the same name.
  void dispose() {
    clearAll();
  }

  // ──────────────────────────────────────────────────────────────────────
  // INTERNAL HELPERS
  // ──────────────────────────────────────────────────────────────────────

  _Slide? _slideAt(TKey key) {
    final nid = _nids[key];
    if (nid == null || nid >= _slideByNid.length) return null;
    return _slideByNid[nid];
  }

  void _setSlide(TKey key, _Slide slide) {
    final nid = _nids[key]!;
    final prev = _slideByNid[nid];
    _slideByNid[nid] = slide;
    if (prev == null) _activeSlideNids.add(nid);
  }

  _Slide? _clearSlide(TKey key) {
    final nid = _nids[key];
    if (nid == null || nid >= _slideByNid.length) return null;
    final prev = _slideByNid[nid];
    if (prev == null) return null;
    _removeAt(nid);
    return prev;
  }

  /// Drops the entry [nid] holds, which must be non-null.
  void _removeAt(int nid) {
    if (_slideByNid[nid]!.x.start != 0.0) _xActiveCount--;
    _slideByNid[nid] = null;
    _activeSlideNids.remove(nid);
  }

  /// Restarts [slide]'s sideways clock from [delta] at [now], keeping
  /// [_xActiveCount] in step with whether its start is zero.
  void _restartSideways(
    _Slide slide,
    double delta,
    Duration now, {
    Duration? duration,
    Curve? curve,
  }) {
    final had = slide.x.start != 0.0;
    final has = delta != 0.0;
    if (had && !has) {
      _xActiveCount--;
    } else if (!had && has) {
      _xActiveCount++;
    }
    slide.x.restart(delta, now, duration: duration, curve: curve);
  }

  /// A duration no longer than [requested], for which a slide animating
  /// from `composedY` (or `composedX`) toward 0 keeps per-frame motion at
  /// [_minPxPerTick] logical pixels or better at 60 Hz. Floored at one
  /// tick so the slide is never instantaneous. The composition call site
  /// explains why the clamp exists at all.
  ///
  /// Why 2 px rather than 1: one pixel per tick (60 px/sec) is
  /// technically visible but borderline on opaque rectangular widgets
  /// such as text and colored rows, where a single-pixel step alternating
  /// between adjacent rows reads as faint flicker rather than motion. Two
  /// pixels per tick (120 px/sec) is reliably perceptible.
  static const int _microsPerTickAt60Hz = 16667;
  static const int _minDurationMicros = _microsPerTickAt60Hz;
  static const double _minPxPerTick = 2.0;

  static Duration _adaptDurationToVisibleMotion(
    Duration requested, {
    required double composedY,
    required double composedX,
  }) {
    final maxAbsDelta = math.max(composedY.abs(), composedX.abs());
    if (maxAbsDelta <= 0.0) return requested;
    final maxMicrosForVisiblePerTick =
        (maxAbsDelta / _minPxPerTick * _microsPerTickAt60Hz).round();
    final clamped = math.min(
      requested.inMicroseconds,
      maxMicrosForVisiblePerTick,
    );
    return Duration(microseconds: math.max(_minDurationMicros, clamped));
  }

  /// Re-baselines every active slide that a batch did NOT touch,
  /// shared by the enabled install/compose path and the disabled-mode
  /// re-base branch (the "no third mechanism" rule). Without this, an
  /// un-touched slide's progress would snap to ~0 after a fresh-ticker
  /// elapsed reset and lerp each delta back to its ORIGINAL
  /// start (visible jump).
  ///
  /// Slides marked `_Slide.preserveProgressOnRebatch` (which the render
  /// layer sets for every slide it installs, composes or re-aims, and for
  /// the slides of active edge ghosts and exit-phantom anchors) are
  /// skipped, so their progress continues uninterrupted across batches and
  /// concurrent mutations (e.g. autoscroll commits) don't reset slides
  /// that should be settling smoothly. Un-touched entries keep each clock's
  /// curve and duration.
  void _rebaselineUntouched(Set<int> touched) {
    if (_activeSlideNids.length == touched.length) return;
    for (final nid in _activeSlideNids) {
      if (touched.contains(nid)) continue;
      final entry = _slideByNid[nid]!;
      if (entry.y.current == 0.0 && entry.x.current == 0.0) {
        // Already settled: let the next tick mark complete and clear.
        continue;
      }
      if (entry.preserveProgressOnRebatch) continue;
      entry.y.restart(entry.y.current, _lastTickElapsed);
      _restartSideways(entry, entry.x.current, _lastTickElapsed);
    }
  }

  void _clearAllSlidesInternal() {
    for (final nid in _activeSlideNids) {
      _slideByNid[nid] = null;
    }
    _activeSlideNids.clear();
    _xActiveCount = 0;
  }

  // ──────────────────────────────────────────────────────────────────────
  // DEBUG
  // ──────────────────────────────────────────────────────────────────────

  /// Verifies [_activeSlideNids] mirrors [_slideByNid] exactly. Throws
  /// [StateError] on inconsistency. Wrapped in `assert` at call sites so
  /// release builds skip it.
  void debugAssertConsistent() {
    int slideCount = 0;
    int xCount = 0;
    for (int nid = 0; nid < _slideByNid.length; nid++) {
      final entry = _slideByNid[nid];
      if (entry != null) {
        if (_nids.keyOf(nid) == null) {
          throw StateError("_slideByNid[$nid] non-null for freed slot");
        }
        if (!_activeSlideNids.contains(nid)) {
          throw StateError(
            "_slideByNid[$nid] non-null but missing from _activeSlideNids",
          );
        }
        slideCount++;
        if (entry.x.start != 0.0) xCount++;
      }
    }
    if (_activeSlideNids.length != slideCount) {
      throw StateError(
        "_activeSlideNids has ${_activeSlideNids.length} entries, "
        "but only $slideCount nids carry a slide slot",
      );
    }
    if (_xActiveCount != xCount) {
      throw StateError(
        "_xActiveCount=$_xActiveCount but $xCount entries have a non-zero "
        "sideways start",
      );
    }
  }
}

/// A delta easing from [start] to exactly 0 over [duration] on [curve],
/// from [startElapsed] of the engine's ticker. [current] is its value at
/// the latest tick.
final class _DeltaClock {
  _DeltaClock(
    this.start, {
    required this.startElapsed,
    required this.duration,
    required this.curve,
  }) : current = start;

  double start;
  double current;
  Duration startElapsed;
  Duration duration;
  Curve curve;

  /// The share of [duration] run at the latest tick, from 0 to 1.
  double progress = 0.0;

  /// Whether no motion is left: the clock has run its duration, or it has
  /// nothing to ease.
  bool get isDone => progress >= 1.0 || (start == 0.0 && current == 0.0);

  /// Starts over from [delta] at [now], on [duration] and [curve] when
  /// given and on its own otherwise.
  void restart(double delta, Duration now, {Duration? duration, Curve? curve}) {
    start = delta;
    current = delta;
    startElapsed = now;
    progress = 0.0;
    if (duration != null) {
      this.duration = duration;
    }
    if (curve != null) {
      this.curve = curve;
    }
  }

  /// Ends the clock where it stands: its delta 0 and its progress 1.
  void finish() {
    progress = 1.0;
    current = 0.0;
  }

  /// Advances to [elapsed] of the ticker and returns whether the clock is
  /// done.
  bool advance(Duration elapsed) {
    if (isDone) {
      return true;
    }
    final totalUs = duration.inMicroseconds;
    final raw = totalUs <= 0
        ? 1.0
        : (elapsed.inMicroseconds - startElapsed.inMicroseconds) / totalUs;
    // 1e-9 epsilon: absorbs floating-point drift from the microsecond
    // division so a clock that should settle exactly at its duration does
    // not linger one extra tick at progress near 0.999999999.
    if (raw >= 1.0 - 1e-9) {
      progress = 1.0;
      current = 0.0;
      return true;
    }
    progress = raw.clamp(0.0, 1.0);
    current = lerpDouble(start, 0.0, curve.transform(progress))!;
    return false;
  }
}

/// One row's FLIP slide: its vertical delta [y] and its sideways delta
/// [x], each on its own clock, so a batch that moves one direction's
/// target restarts only that one. Complete when both clocks are done.
final class _Slide {
  _Slide({
    required double deltaY,
    required double deltaX,
    required Duration startElapsed,
    required Duration duration,
    required Curve curve,
  }) : y = _DeltaClock(
         deltaY,
         startElapsed: startElapsed,
         duration: duration,
         curve: curve,
       ),
       x = _DeltaClock(
         deltaX,
         startElapsed: startElapsed,
         duration: duration,
         curve: curve,
       );

  final _DeltaClock y;
  final _DeltaClock x;

  /// When true, [SlideAnimationEngine]'s re-baseline of the slides a
  /// batch leaves untouched skips this one. Set by the render layer,
  /// through `TreeController.markSlidePreserveProgress`, for every slide
  /// it installs, composes or re-aims, and for the slides of active edge
  /// ghosts and exit-phantom anchors; cleared by composition.
  bool preserveProgressOnRebatch = false;

  /// Bumped by every in-place restart of a clock that composition or a
  /// re-base makes. The completion cleanup compares stamps as well as
  /// identity, since a listener of the tick that completed this slide may
  /// have composed onto it in place.
  int installStamp = 0;

  bool get isComplete => y.isDone && x.isDone;
}

/// One running term of the extent debt: [clock] easing it to 0, for the
/// render host [host] that installed it.
final class _ExtentDebtTerm {
  _ExtentDebtTerm({required this.host, required this.clock});

  final Object host;
  final _DeltaClock clock;
}

typedef _CapturedSlide = ({
  int nid,
  _Slide slide,
  int stamp,
  double delta,
  double deltaX,
});

/// The slides a [SlideAnimationEngine] ran at one moment, from
/// [SlideAnimationEngine.capture], for
/// [SlideAnimationEngine.forEachAdvancedSince].
final class SlideCapture {
  SlideCapture._(this._slides);

  final List<_CapturedSlide> _slides;
}
