/// Single-slot pending-baseline buffer used by the slide pipeline.
///
/// `RenderSliverTree.beginSlideBaseline` captures the current painted
/// offsets BEFORE a structural mutation; the next `performLayout`
/// consumes that snapshot to install a FLIP slide. Only one baseline per
/// frame is meaningful, so staging is FIRST-WINS: the first caller
/// captured the truly-painted positions, while a later one would read
/// already-mutated state.
///
/// This class owns the slot and the staged baseline it holds. It is one of
/// the two collaborators `SlideComposer` holds, the other being
/// `GhostRegistry`.
library;

import 'dart:typed_data';

import 'package:flutter/animation.dart' show Curve;

import '_animation_coordinator.dart' show ExtentCapture;
import '_reorder_preview_engine.dart' show PreviewCapture;
import '_slide_animation_engine.dart' show SlideCapture;
import '_viewport_snapshot.dart';

/// How a stage placed a row it did not place at its structural top with
/// no slide: from a base, [y] and [x] in sliver scroll space, plus the
/// row's slide as it painted, [slideY] and [slideX]. [slideY] is made of
/// the row's FLIP delta, [flipY], and its held make-room offset, [heldY].
///
/// With an [edge], the base is that live edge of the stage's viewport, so
/// the row moves with the edge. With [exitRecord], the base is the exit
/// record's painted base and the slide the hidden row's own; otherwise
/// the base is the visible row's and [slideY] its slide as it paints from
/// that base.
///
/// [order] is the stage's visible index of a visible row, whose base off
/// any edge is the structural top the stage summed, and -1 for an exit
/// record, whose base the stage read from its anchor's last layout.
typedef StagedBase = ({
  double y,
  double x,
  double slideY,
  double flipY,
  double heldY,
  double slideX,
  ViewportEdge? edge,
  bool exitRecord,
  int order,
});

/// Internal record bound to a single staged baseline. Held privately so
/// the slot can guarantee duration and curve are present together when
/// staging succeeds.
final class _SlideBaseline<TKey> {
  const _SlideBaseline({
    required this.offsets,
    required this.duration,
    required this.curve,
    required this.stagedExtents,
    required this.stagedNids,
    required this.stagedMeasured,
    required this.bases,
    required this.slides,
    required this.previews,
    required this.extentAnimations,
    required this.fixed,
  });

  final Map<TKey, ({double y, double x})> offsets;
  final Duration duration;
  final Curve curve;
  final Float64List stagedExtents;
  final Int32List stagedNids;
  final Uint8List stagedMeasured;
  final Map<TKey, StagedBase>? bases;
  final SlideCapture? slides;
  final PreviewCapture previews;
  final ExtentCapture? extentAnimations;
  final Set<TKey>? fixed;
}

/// Holds at most one staged baseline, plus a stamp letting a late expiry
/// check tell whether the stage it was scheduled for is still pending.
///
/// The caller contract is that every successful [stage] is followed by a
/// same-frame mutation that triggers layout, whose [consume] then takes
/// the baseline. [discardIfStale] is the backstop for when that does not
/// happen.
class SlideBaselineSlot<TKey> {
  /// The staged baseline, or null when the slot is empty.
  _SlideBaseline<TKey>? _pending;

  /// Monotonic counter, incremented on every successful [stage] so that
  /// no two stages ever share an identity.
  int _stamp = 0;

  /// Stamp of the baseline currently in the slot.
  ///
  /// This is what lets the expiry backstop discard exactly the stage it
  /// was scheduled for: consume, reset and re-stage all change the
  /// pending identity, so a check that arrives late becomes a no-op
  /// instead of discarding a newer baseline.
  int _pendingStamp = 0;

  /// Stamp of the pending baseline. Only meaningful while [isStaged].
  int get pendingStamp => _pendingStamp;

  /// Stages a baseline. First-wins per frame: returns `true` if the slot
  /// was empty and the baseline was accepted, `false` if a prior stage
  /// in the same frame already filled the slot.
  ///
  /// [stagedExtents] holds, by visible index, the current extent of each
  /// row of the visible order at the stage; its length is the visible
  /// count, and the first that many keys of [offsets] are those rows in
  /// visible order.
  ///
  /// [stagedNids] holds, by the same index, the nid of each of those rows.
  ///
  /// [stagedMeasured] holds, by the same index, 1 for each row whose
  /// extent at the stage was its measured extent, with no extent
  /// animation running on it, and 0 for every other row.
  ///
  /// [bases] holds, for each key of [offsets] whose position is not its
  /// structural top with no slide, the parts its position was made of,
  /// null when there are none.
  ///
  /// [slides] holds the FLIP slides running at the stage, null when none
  /// runs.
  ///
  /// [previews] holds the make-room preview as it stood at the stage.
  ///
  /// [extentAnimations] holds the extent animations running on rows of the
  /// visible order at the stage, null when none runs.
  ///
  /// [fixed] holds the keys of [offsets] whose position the caller gave
  /// rather than the stage measured, null when there are none.
  bool stage({
    required Map<TKey, ({double y, double x})> offsets,
    required Duration duration,
    required Curve curve,
    required Float64List stagedExtents,
    required Int32List stagedNids,
    required Uint8List stagedMeasured,
    required Map<TKey, StagedBase>? bases,
    required SlideCapture? slides,
    required PreviewCapture previews,
    required ExtentCapture? extentAnimations,
    required Set<TKey>? fixed,
  }) {
    if (_pending != null) return false;
    _pending = _SlideBaseline<TKey>(
      offsets: offsets,
      duration: duration,
      curve: curve,
      stagedExtents: stagedExtents,
      stagedNids: stagedNids,
      stagedMeasured: stagedMeasured,
      bases: bases,
      slides: slides,
      previews: previews,
      extentAnimations: extentAnimations,
      fixed: fixed,
    );
    _pendingStamp = ++_stamp;
    return true;
  }

  /// The expiry backstop: discards the pending baseline only when it is
  /// still the stage identified by [stamp].
  ///
  /// Returns true when a discard actually happened, which means the
  /// caller contract was violated. A successful [stage] was not followed
  /// by a same-frame layout-triggering mutation, so its baseline was
  /// never consumed.
  bool discardIfStale(int stamp) {
    if (_pending == null || _pendingStamp != stamp) {
      return false;
    }
    _pending = null;
    return true;
  }

  /// Takes the staged baseline, if any, and empties the slot so the next
  /// frame's first [stage] can win it.
  ({
    Map<TKey, ({double y, double x})> offsets,
    Duration duration,
    Curve curve,
    Float64List stagedExtents,
    Int32List stagedNids,
    Uint8List stagedMeasured,
    Map<TKey, StagedBase>? bases,
    SlideCapture? slides,
    PreviewCapture previews,
    ExtentCapture? extentAnimations,
    Set<TKey>? fixed,
  })?
  consume() {
    final pending = _pending;
    if (pending == null) return null;
    _pending = null;
    return (
      offsets: pending.offsets,
      duration: pending.duration,
      curve: pending.curve,
      stagedExtents: pending.stagedExtents,
      stagedNids: pending.stagedNids,
      stagedMeasured: pending.stagedMeasured,
      bases: pending.bases,
      slides: pending.slides,
      previews: pending.previews,
      extentAnimations: pending.extentAnimations,
      fixed: pending.fixed,
    );
  }

  /// Whether a baseline is currently staged and not yet consumed.
  bool get isStaged => _pending != null;

  /// Discards a staged baseline without consuming it. Used on
  /// controller swap (render object's controller setter) so a baseline
  /// staged against the old controller doesn't leak into the new one.
  void reset() {
    _pending = null;
  }
}
