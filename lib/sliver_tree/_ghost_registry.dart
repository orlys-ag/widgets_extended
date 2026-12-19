/// Edge-ghost lifecycle registry: install, re-evaluate under scroll,
/// re-promote when the true structural row re-enters the viewport,
/// prune on settle, and resolve a ghost's painted base Y on demand.
///
/// Edge ghosts are rows whose new structural position is off-screen
/// when a slide animation begins. Instead of painting them at their
/// invisible structural Y, the render layer anchors them to the
/// viewport edge they're nearest to and slides them in / out from
/// there. The actual painted Y is derived **live** from the current
/// viewport via [GhostBaseResolver.baseFor], so the ghost stays pinned
/// to the live edge under concurrent scrolling.
///
/// This file also defines the [GhostBaseResolver] interface, the narrow
/// paint-time read contract that `RenderSliverTree` holds.
library;

import 'package:flutter/animation.dart' show Curve;
import 'package:flutter/foundation.dart' show visibleForTesting;

import '_viewport_snapshot.dart';
import 'tree_controller.dart';

/// Paint-time read contract for edge ghosts. Held by `RenderSliverTree`
/// in `applyPaintTransform`, `childMainAxisPosition`, `paint`, and the
/// hit-test admission path. Same idiom as `AnimationReader`: a narrow
/// abstract interface lets paint-side tests stub it without constructing
/// a full ghost registry.
abstract class GhostBaseResolver<TKey> {
  /// Returns the live scroll-space base Y for [key] if it is currently
  /// an edge ghost, `null` otherwise. Caller composes the result with
  /// the row's slide delta separately (the resolver is unaware of
  /// per-frame slide progress).
  double? baseFor(TKey key, ViewportSnapshot viewport);

  /// Whether any edge ghosts are currently active. Render-side fast
  /// paths use this to skip ghost-related work when there are none.
  bool get hasGhosts;

  /// Returns the edge entry for [key] if it is currently a ghost. Used
  /// by paint/hit-test sites that need both the side AND timing info
  /// (the resolver-only [baseFor] discards the side after resolving).
  ({ViewportEdge edge, Duration duration, Curve curve})? entryFor(TKey key);
}

/// Active-edge-ghost entry shape. Named so the registry's lifecycle
/// methods can refer to it without re-spelling the tuple at every
/// signature.
typedef GhostEntry = ({ViewportEdge edge, Duration duration, Curve curve});

/// How the slide clamp treats a row a baseline consume slides, by whether
/// it is meaningfully visible where it was painted (its prior) and where
/// it lands (its target). See [GhostRegistry.classifyClamp].
enum ClampClass {
  /// Slides from its prior: on screen at both ends, or off screen at both
  /// with a slide in flight to compose against.
  animate,

  /// Slides in from a viewport edge: off screen at its prior, on screen
  /// at its target.
  slideIn,

  /// Slides out to a viewport edge as an edge ghost: on screen at its
  /// prior, off screen at its target.
  ghost,

  /// Gets no slide: off screen at both ends with none in flight.
  drop,
}

/// A row [GhostRegistry.applyClampAndInstallNewGhosts] classified: its
/// key and nid, its [prior] (the painted top the baseline held for it
/// before the clamp rewrote it), its [target] (the structural top the
/// consume's snapshot gave it, the composed slide delta taken out), and
/// whether it had a FLIP slide in flight. Lengths in sliver scroll space.
typedef ClampCandidate<TKey> = ({
  TKey key,
  int nid,
  double prior,
  double target,
  bool inFlight,
});

/// A slide a layout aimed from a row's painted top `prior` to the
/// structural top `target` it read before measuring its rows, on
/// `duration` and `curve`. Lengths in sliver scroll space.
typedef EdgeSlideAim<TKey> = ({
  TKey key,
  int nid,
  double prior,
  double target,
  Duration duration,
  Curve curve,
});

/// Owns the active edge-ghost set and its lifecycle.
///
/// The lifecycle methods run from `RenderSliverTree.performLayout`'s
/// slide pipeline in a fixed step order, named per method below; the read
/// API ([baseFor], [hasGhosts], [entryFor], [activeKeys]) is what paint
/// and hit-testing consult.
///
/// Ghost lifecycle reads FLIP-ONLY slide state, never the composed
/// FLIP-plus-preview delta, because a ghost exists to animate a FLIP
/// slide while a make-room preview offset is a separate HELD
/// displacement. [pruneSettled] and [applyClampAndInstallNewGhosts] are
/// the two sites where that distinction bites, and both explain the
/// consequence of getting it wrong.
class GhostRegistry<TKey, TData> implements GhostBaseResolver<TKey> {
  GhostRegistry({required TreeController<TKey, TData> controller})
    : _controller = controller;

  TreeController<TKey, TData> _controller;

  /// Render-supplied structural-offset resolver, mapping a visible index
  /// and nid to a structural scroll-space y. When set,
  /// [_computeTrueStructuralAt] resolves in O(1) from the offsets the
  /// render layer's last layout stored instead of a prefix-sum walk,
  /// which is worth it because [normalizeForViewport] runs per scroll
  /// frame while ghosts exist. [reEvaluateGhostStatus] is given the
  /// consume's own tops instead, as a mutation changes the order those
  /// offsets hold. Optional, so the registry stays decoupled and
  /// standalone-testable.
  double Function(int index, int nid)? structuralYOf;

  /// Active edge ghosts keyed by emerging row key. The registry owns
  /// this map; the render layer consults it only through the read API
  /// ([baseFor], [hasGhosts], [entryFor]) and the lifecycle methods
  /// below.
  Map<TKey, GhostEntry>? _entries;

  // ──────────────────────────────────────────────────────────────────────
  // Controller swap
  // ──────────────────────────────────────────────────────────────────────

  /// Re-bind to a new controller. Used when `RenderSliverTree.controller`
  /// changes; the caller separately calls [reset] to drop any state
  /// staged against the old controller's keys.
  void rebindController(TreeController<TKey, TData> controller) {
    _controller = controller;
  }

  // ──────────────────────────────────────────────────────────────────────
  // Read API: GhostBaseResolver
  // ──────────────────────────────────────────────────────────────────────

  @override
  double? baseFor(TKey key, ViewportSnapshot viewport) {
    final entries = _entries;
    if (entries == null) return null;
    final entry = entries[key];
    if (entry == null) return null;
    return viewport.baseForEdge(entry.edge);
  }

  @override
  bool get hasGhosts => _entries != null && _entries!.isNotEmpty;

  /// Number of live entries. Exposed for tests that verify ghost
  /// lifecycle (paint purity, per-layout pruning, etc.). Zero when the
  /// backing map is null.
  @visibleForTesting
  int get debugEntryCount => _entries == null ? 0 : _entries!.length;

  @override
  GhostEntry? entryFor(TKey key) => _entries?[key];

  /// Iteration over the active ghost keys, consulted by the render
  /// layer's ghost paint pass and its hit-test admission. Empty when no
  /// ghosts are active. A caller that may mutate the registry while
  /// iterating must snapshot with `toList()` first.
  Iterable<TKey> get activeKeys =>
      _entries?.keys ?? const Iterable<Never>.empty();

  // ──────────────────────────────────────────────────────────────────────
  // Lifecycle: called from RenderSliverTree.performLayout's slide
  // pipeline, in the step order documented there.
  // ──────────────────────────────────────────────────────────────────────

  /// Lazy-prune entries whose slide has settled or whose key has been
  /// freed.
  ///
  /// "Settled" is FLIP-ONLY ([TreeController.getFlipSlideDeltaNid]), not
  /// the composed delta. A ghost exists to animate a FLIP slide whose
  /// destination is off-screen, so once that slide reaches zero the ghost
  /// has nothing left to do, while a make-room preview offset on the same
  /// row is a separate HELD displacement that must not keep it alive.
  /// Switching this to the composed delta retains settled ghosts for as
  /// long as a drag holds its preview, and a retained ghost forces every
  /// drop-target lookup onto the O(N) full scan in
  /// `RenderSliverTree.findRowAtPaintedY`.
  ///
  /// The X read needs no equivalent: it is already FLIP-only, because
  /// previews are Y offsets.
  void pruneSettled() {
    final exits = _entries;
    if (exits == null) return;
    exits.removeWhere((key, _) {
      final nid = _controller.nidOf(key);
      if (nid < 0) return true;
      return _controller.getFlipSlideDeltaNid(nid) == 0.0 &&
          _controller.getSlideDeltaXNid(nid) == 0.0;
    });
    if (exits.isEmpty) _entries = null;
  }

  /// Drops entries that became exit phantoms this cycle, which happens
  /// when an edge-ghost row is reparented under a hidden parent: the
  /// exit-phantom mechanism takes that row over from here.
  void dropForKeysThatBecameAnchorGhosts(Iterable<TKey> anchorGhostKeys) {
    final exits = _entries;
    if (exits == null) return;
    for (final key in anchorGhostKeys) {
      exits.remove(key);
    }
    if (exits.isEmpty) _entries = null;
  }

  /// Clears all entries unconditionally. Used by the render layer's
  /// Step 9 and Step 0b cleanup when `controller.hasActiveFlipSlides` is
  /// false. That gate is FLIP-only for the same reason [pruneSettled]'s
  /// criterion is: a held preview keeps the COMPOSED `hasActiveSlides`
  /// true for a whole drag, and ghosts belong to FLIP slides.
  void clearAll() {
    _entries = null;
  }

  /// The row's true structural Y, with no slide delta applied, or -1 when
  /// the row is not in `visibleNodes`.
  ///
  /// The index resolves through the controller's O(1) reverse index,
  /// which is worth it because [normalizeForViewport] runs this per ghost
  /// on EVERY scroll frame while ghosts exist. The offset comes from
  /// [structuralYOf] when wired, also O(1); the fallback prefix-sums
  /// current extents up to the index, exact but O(index).
  double _computeTrueStructuralAt(TKey key) {
    final nid = _controller.nidOf(key);
    if (nid < 0) return -1.0;
    final index = _controller.visibleIndexOfNid(nid);
    if (index < 0) return -1.0;
    final resolver = structuralYOf;
    if (resolver != null) {
      return resolver(index, nid);
    }
    final orderNids = _controller.orderNidsView;
    double structural = 0.0;
    for (int i = 0; i < index; i++) {
      structural += _controller.getCurrentExtentNid(orderNids[i]);
    }
    return structural;
  }

  /// Step 4: re-evaluate every active edge ghost. Three outcomes per row:
  ///
  /// - **Re-promote** (true structural now in viewport): remove from
  ///   entries, override `current[key]` to structural-based form so
  ///   the engine composes the slide back to a normal slide ending at
  ///   the visible position.
  /// - **Direction flip** (still off-screen but the OPPOSITE side from
  ///   the captured edge): update the entry's edge side (preserving
  ///   original duration/curve) and override `current[key]` with the
  ///   new live edge base.
  /// - **Stays-same-edge**: left untouched, because the existing slide
  ///   already targets the right edge. NOT added to
  ///   `ghostKeysTouchedThisCycle`, so Step 6 removes it from the batch.
  ///
  /// [structuralTopAt] gives the structural top of a visible index in the
  /// visible order this consume installs against; the render layer's
  /// per-nid offsets still hold the last layout's order.
  void reEvaluateGhostStatus({
    required Map<TKey, ({double y, double x})> baseline,
    required Map<TKey, ({double y, double x})> current,
    required ViewportSnapshot viewport,
    required Duration duration,
    required Curve curve,
    required Set<TKey> ghostKeysTouchedThisCycle,
    required double Function(int index) structuralTopAt,
  }) {
    final exits = _entries;
    if (exits == null) return;
    for (final key in exits.keys.toList()) {
      final nid = _controller.nidOf(key);
      if (nid < 0) continue;
      final index = _controller.visibleIndexOfNid(nid);
      if (index < 0) continue; // row left visibleNodes
      final trueStructuralY = structuralTopAt(index);
      final slideY = _controller.getSlideDeltaNid(nid);
      final slideX = _controller.getSlideDeltaXNid(nid);
      final indent = _controller.getIndent(key);
      if (viewport.meaningfullyVisible(
        y: trueStructuralY,
        extent: _controller.getCurrentExtentNid(nid),
      )) {
        // Re-promote.
        current[key] = (y: trueStructuralY + slideY, x: indent + slideX);
        exits.remove(key);
        ghostKeysTouchedThisCycle.add(key);
      } else {
        final newEdge = viewport.edgeFor(trueStructuralY);
        final entry = exits[key]!;
        if (newEdge != entry.edge) {
          // Direction flip. Update the entry; keep original duration/curve.
          exits[key] = (
            edge: newEdge,
            duration: entry.duration,
            curve: entry.curve,
          );
          current[key] = (
            y: viewport.baseForEdge(newEdge) + slideY,
            x: indent + slideX,
          );
          ghostKeysTouchedThisCycle.add(key);
        }
        // else: stays-same-edge, so do NOT add it to the touched set.
        // Step 6 removes it from the batch, and its slide runs on as it
        // was.
      }
    }
    if (exits.isEmpty) _entries = null;
  }

  /// The slide clamp's rule for one row: its class, and `startY`, the
  /// painted top its slide starts from in sliver scroll space, with the
  /// viewport [edge] it slides out to for a [ClampClass.ghost].
  ///
  /// A row is on screen at [prior] or [target] when it is meaningfully
  /// visible there at [extent] in [viewport]. A slide-in starts at the
  /// edge nearest its prior: past the overhang for an initial install, or
  /// just inside the edge when [inFlight], so the composed slide is
  /// painted on screen at t = 0. Every other class starts at [prior].
  static ({ClampClass cls, double startY, ViewportEdge? edge}) classifyClamp({
    required double prior,
    required double target,
    required double extent,
    required bool inFlight,
    required ViewportSnapshot viewport,
  }) {
    final priorOn = viewport.meaningfullyVisible(y: prior, extent: extent);
    final targetOn = viewport.meaningfullyVisible(y: target, extent: extent);
    if (priorOn && targetOn) {
      return (cls: ClampClass.animate, startY: prior, edge: null);
    }
    if (!priorOn && !targetOn) {
      return (
        cls: inFlight ? ClampClass.animate : ClampClass.drop,
        startY: prior,
        edge: null,
      );
    }
    if (!priorOn) {
      final double startY;
      if (!inFlight) {
        startY = prior < viewport.top
            ? viewport.top - viewport.overhangPx
            : viewport.bottom + viewport.overhangPx;
      } else {
        const epsilon = 0.5;
        startY = prior < viewport.top
            ? viewport.top + epsilon
            : viewport.bottom - epsilon;
      }
      return (cls: ClampClass.slideIn, startY: startY, edge: null);
    }
    return (
      cls: ClampClass.ghost,
      startY: prior,
      edge: viewport.edgeFor(target),
    );
  }

  /// Installs an edge-ghost entry for [key] on [edge], as Step 5 installs
  /// one for a row that slides out of the viewport.
  void installEdgeGhost(
    TKey key, {
    required ViewportEdge edge,
    required Duration duration,
    required Curve curve,
  }) {
    (_entries ??= <TKey, GhostEntry>{})[key] = (
      edge: edge,
      duration: duration,
      curve: curve,
    );
  }

  /// Removes [key]'s edge-ghost entry, if any.
  void removeEntry(TKey key) {
    final exits = _entries;
    if (exits == null) return;
    exits.remove(key);
    if (exits.isEmpty) _entries = null;
  }

  /// Step 5: clamp slide-IN starts and install new edge ghosts for
  /// slide-OUT cases. Skips keys already handled by Step 4.
  ///
  /// Each row it classifies, by [classifyClamp], is appended to
  /// [candidatesOut] when given, with its prior and target from before
  /// the clamp rewrites them.
  ///
  /// A row for which [hasExitRecord] answers true gets no entry: its exit
  /// record already aimed it at its anchor or at the viewport edge, and
  /// the exit ghost pass paints it from that same base, so an entry would
  /// paint the row a second time, from another base.
  ///
  /// A row whose top the batch leaves where its slide draws it (its
  /// baseline and current Y equal) keeps its vertical course: the clamp
  /// neither starts it at an edge nor makes it an edge ghost, and the
  /// engine restarts only the sideways clock of a row whose indent the
  /// batch changes. Of those rows, only one the clamp drops, off screen at
  /// both ends with no slide in flight, leaves the batch.
  void applyClampAndInstallNewGhosts({
    required Map<TKey, ({double y, double x})> baseline,
    required Map<TKey, ({double y, double x})> current,
    required ViewportSnapshot viewport,
    required Duration duration,
    required Curve curve,
    required Set<TKey> ghostKeysTouchedThisCycle,
    required bool Function(TKey key) hasExitRecord,
    List<ClampCandidate<TKey>>? candidatesOut,
  }) {
    final keysToProcess = <TKey>[];
    for (final key in baseline.keys) {
      if (current.containsKey(key)) keysToProcess.add(key);
    }
    final exits = _entries;
    for (final key in keysToProcess) {
      // Skip direction-flipped and stays-same ghosts: they are still in
      // `exits`, and `reEvaluateGhostStatus` already set up their
      // composition (baseline is the ghost-painted value from the
      // snapshot, current is edge_y + slideY). Re-running the clamp here
      // would interfere.
      if (exits != null && exits.containsKey(key)) continue;
      final prior = baseline[key]!;
      final curr = current[key]!;
      final nid = _controller.nidOf(key);
      final slideY = nid >= 0 ? _controller.getSlideDeltaNid(nid) : 0.0;
      final slideX = nid >= 0 ? _controller.getSlideDeltaXNid(nid) : 0.0;
      // Two Y values, two roles; do not "simplify" them back into one.
      //
      // `slideY` is COMPOSED (FLIP + held make-room preview) and feeds
      // the painted-position arithmetic: `targetY = curr.y - slideY`
      // recovers the structural destination from a snapshot that bakes
      // the composed delta in, and the ghost-install write below puts
      // `edgeY + slideY` back into the same painted space. Painted
      // position is structural + FLIP + preview everywhere, without
      // exception.
      //
      // `flipY` answers the predicate: does the ENGINE hold a slide to
      // compose against? A held preview offset is a paint-only
      // displacement, not an engine slide. Switching this to the composed
      // delta installs slides for rows invisible both before and after
      // the mutation, extending the FLIP-active window (and with it ghost
      // cleanup) for nothing, and routes slide-INs onto the
      // just-inside-the-edge composition clamp instead of the
      // edge-plus-overhang initial-install clamp.
      final flipY = nid >= 0 ? _controller.getFlipSlideDeltaNid(nid) : 0.0;
      final hasInFlightSlide = flipY != 0.0 || slideX != 0.0;
      final rowExtent = nid >= 0 ? _controller.getCurrentExtentNid(nid) : 0.0;

      // `curr` includes the existing slide delta so the engine can
      // compose from the currently painted position. Viewport admission
      // decisions need the destination paint base instead.
      final targetY = curr.y - slideY;
      candidatesOut?.add((
        key: key,
        nid: nid,
        prior: prior.y,
        target: targetY,
        inFlight: hasInFlightSlide,
      ));
      final clamp = classifyClamp(
        prior: prior.y,
        target: targetY,
        extent: rowExtent,
        inFlight: hasInFlightSlide,
        viewport: viewport,
      );
      switch (clamp.cls) {
        case ClampClass.animate:
          // On screen at both ends, or off screen at both with a slide in
          // flight: leave (baseline, current) as-is, so the engine
          // composes the existing slide toward its new destination.
          continue;
        case ClampClass.drop:
          baseline.remove(key);
          current.remove(key);
          continue;
        case ClampClass.slideIn || ClampClass.ghost when prior.y == curr.y:
          // The batch leaves the row's top where its slide draws it, so
          // the engine restarts no vertical clock and the slide runs on;
          // starting it at an edge or aiming it at one would restart it
          // from there.
          continue;
        case ClampClass.slideIn:
          baseline[key] = (y: clamp.startY, x: prior.x);
          continue;
        case ClampClass.ghost:
          if (hasExitRecord(key)) {
            continue;
          }
          break;
      }
      final edge = clamp.edge!;
      final edgeY = viewport.baseForEdge(edge);
      if (baseline[key]!.y == edgeY) continue;
      final indent = _controller.getIndent(key);
      current[key] = (y: edgeY + slideY, x: indent + slideX);
      (_entries ??= <TKey, GhostEntry>{})[key] = (
        edge: edge,
        duration: duration,
        curve: curve,
      );
      ghostKeysTouchedThisCycle.add(key);
    }
  }

  /// Step 6: keeps every ghost-stays-same-edge entry's slide out to its
  /// edge out of the engine batch, so the engine does not re-aim it at
  /// the row's place. An entry whose sideways position the batch changes
  /// stays in it with that change alone, its current Y set to its
  /// baseline Y, so the engine restarts only its sideways clock; every
  /// other is removed from the batch.
  void limitStaysToSideways({
    required Map<TKey, ({double y, double x})> baseline,
    required Map<TKey, ({double y, double x})> current,
    required Set<TKey> ghostKeysTouchedThisCycle,
  }) {
    final exits = _entries;
    if (exits == null) return;
    for (final key in exits.keys) {
      if (ghostKeysTouchedThisCycle.contains(key)) continue;
      final prior = baseline[key];
      final now = current[key];
      if (prior != null && now != null && prior.x != now.x) {
        current[key] = (y: prior.y, x: now.x);
        continue;
      }
      baseline.remove(key);
      current.remove(key);
    }
  }

  /// Normalize entries for the supplied [viewport], in a layout that
  /// consumes no baseline; a consuming layout's [reEvaluateGhostStatus]
  /// makes the same decisions within its batch. For each active edge
  /// ghost:
  ///
  ///   1. If its true structural Y now intersects [viewport], remove
  ///      from the map and install a re-promotion slide from the live
  ///      edge base to structural Y.
  ///   2. Else, recompute the side via [viewport.edgeFor]. On change,
  ///      update the stored side and install a fresh slide from old-edge
  ///      live base to new-edge live base.
  ///   3. Else (stays-same edge), do nothing.
  ///
  /// Each re-promotion is added to [promotedOut] with the painted top it
  /// slides from and the structural top it aims at, which [structuralYOf]
  /// reads from the last layout, so that the layout can re-aim it on the
  /// tops it measures.
  void normalizeForViewport({
    required ViewportSnapshot viewport,
    List<EdgeSlideAim<TKey>>? promotedOut,
  }) {
    final exits = _entries;
    if (exits == null) return;
    final keys = exits.keys.toList();
    final groups =
        <
          (Duration duration, Curve curve),
          ({
            Map<TKey, ({double y, double x})> baseline,
            Map<TKey, ({double y, double x})> current,
          })
        >{};
    for (final key in keys) {
      final trueStructuralY = _computeTrueStructuralAt(key);
      if (trueStructuralY < 0) continue;
      final nid = _controller.nidOf(key);
      if (nid < 0) continue;
      final entry = exits[key]!;
      final slideY = _controller.getSlideDeltaNid(nid);
      final slideX = _controller.getSlideDeltaXNid(nid);
      final indent = _controller.getIndent(key);
      final structVisible = viewport.meaningfullyVisible(
        y: trueStructuralY,
        extent: _controller.getCurrentExtentNid(nid),
      );
      if (structVisible) {
        final groupKey = (entry.duration, entry.curve);
        final group = groups.putIfAbsent(
          groupKey,
          () => (
            baseline: <TKey, ({double y, double x})>{},
            current: <TKey, ({double y, double x})>{},
          ),
        );
        group.baseline[key] = (
          y: viewport.baseForEdge(entry.edge) + slideY,
          x: indent + slideX,
        );
        group.current[key] = (y: trueStructuralY + slideY, x: indent + slideX);
        promotedOut?.add((
          key: key,
          nid: nid,
          prior: viewport.baseForEdge(entry.edge) + slideY,
          target: trueStructuralY,
          duration: entry.duration,
          curve: entry.curve,
        ));
        exits.remove(key);
        continue;
      }
      final newEdge = viewport.edgeFor(trueStructuralY);
      if (newEdge != entry.edge) {
        final groupKey = (entry.duration, entry.curve);
        final group = groups.putIfAbsent(
          groupKey,
          () => (
            baseline: <TKey, ({double y, double x})>{},
            current: <TKey, ({double y, double x})>{},
          ),
        );
        final oldBaseY = viewport.baseForEdge(entry.edge);
        final newBaseY = viewport.baseForEdge(newEdge);
        group.baseline[key] = (y: oldBaseY + slideY, x: indent + slideX);
        group.current[key] = (y: newBaseY + slideY, x: indent + slideX);
        exits[key] = (
          edge: newEdge,
          duration: entry.duration,
          curve: entry.curve,
        );
        continue;
      }
      // Stays-same edge: no update needed.
    }
    if (exits.isEmpty) _entries = null;

    for (final entry in groups.entries) {
      _controller.animateSlideFromOffsets(
        entry.value.baseline,
        entry.value.current,
        duration: entry.key.$1,
        curve: entry.key.$2,
      );
      // Re-set preserve-progress for re-promoted / direction-flipped
      // slides: composition resets the flag and re-promoted keys are
      // no longer in `_entries`, so `_syncPreserveProgressFlags`
      // doesn't catch them.
      for (final key in entry.value.current.keys) {
        _controller.markSlidePreserveProgress(key);
      }
    }
  }

  /// Sets the preserve-progress flag for every active edge ghost. Only
  /// ever sets it: the engine clears the flag implicitly when the slide
  /// entry is destroyed.
  void syncPreserveProgressFlags() {
    final exits = _entries;
    if (exits == null) return;
    for (final key in exits.keys) {
      _controller.markSlidePreserveProgress(key);
    }
  }

  /// Drops every entry. The teardown path, reached through
  /// `SlideComposer.reset` on a controller swap or render-object reset,
  /// where the whole set is void regardless of slide state. [clearAll] is
  /// the per-frame counterpart and carries the FLIP-only gating contract.
  void reset() {
    _entries = null;
  }
}
