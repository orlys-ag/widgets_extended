/// Render object for [SliverTree] that handles sliver layout and painting.
library;

import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '_animation_coordinator.dart' show ExtentCapture;
import '_ghost_registry.dart';
import '_layout_admission_policy.dart';
import '_slide_baseline_slot.dart' show StagedBase;
import '_slide_composer.dart';
import '_sticky_header_computer.dart';
import '_viewport_snapshot.dart';
import 'reorder_render_port.dart';
import 'sliver_tree_element.dart';
import 'tree_controller.dart';
import 'types.dart';

// `ViewportSnapshot` / `ViewportEdge` live in `_viewport_snapshot.dart`.
// Pending FLIP baselines and active edge ghosts are owned by
// `SlideComposer` (composed sub-objects `SlideBaselineSlot` and
// `GhostRegistry`): see `_slide_composer.dart`. The render object
// here is purely the orchestrator.

/// Role of a phantom-anchored sliding row, selecting how
/// [RenderSliverTree._resolvePhantomAnchorBounds] computes its clip.
///
/// The clip helper is a chokepoint with two callers whose intent is
/// OPPOSITE, so the rule must branch on the role:
///
/// - [entry]: a previously-hidden node reparented INTO view that must
///   EMERGE past its anchor. A plain half-plane clip applies: the anchor
///   occludes the START of the trajectory, and as the row slides away the
///   half-plane reveals progressively more of it. There is NO header
///   repaint over this row, so the band/far-overhang rule MUST NOT reach
///   it.
/// - [exit]: a row purged from `visibleNodes` sliding INTO a collapsed
///   header to DISAPPEAR. Reached ONLY for a CLIPPED ghost record, and
///   both of its branches EXCLUDE the destination header's PAINTED band
///   outright, which is also what bounds the FAR overhang of a tall card
///   past that band. Nothing repaints the band on top of the ghost:
///   Pass A.7 covers EDGE-painted ghosts only, and Pass B repaints a
///   sticky anchor for its own reasons, not for this clip.
enum PhantomClipRole { entry, exit }

/// What a baseline consume hands the end of the same layout, which
/// re-bases the slides it installed once the layout has measured the rows
/// it placed by estimate ([RenderSliverTree._finishConsumedBaseline]).
///
/// - `duration`, `curve`, `viewport`: the consume's slide spec and
///   viewport.
/// - `consumeTotal`: the structural total the consume's snapshot summed,
///   before this layout measured anything.
/// - `candidates`: the rows the slide clamp classified.
/// - `settled`: each visible row's settled top at the consume, the base
///   of an exit ghost's destination.
/// - `clippedExits`: each exit-ghost record the consume made against an
///   on-screen anchor, with the tuck its destination subtracted.
/// - `unbaselined`: the visible rows the baseline held no prior for, in
///   visible order, with their visible index.
/// - `preTotal`: the total, in sliver scroll space, of the rows visible
///   at the stage: each still visible at the extent it showed at the
///   stage when that was its measured extent and no extent animation runs
///   on it at the consume, and otherwise at its extent at the consume;
///   each hidden since at the extent it showed at the stage; and each
///   freed at 0. `preTotal - consumeTotal` is what the batch's joined and
///   left rows change, plus each change a measurement by another host on
///   the same controller made to a still-visible row since the stage.
/// - `joined`: the visible rows the stage held no prior for, those given
///   a phantom prior and the unbaselined ones, with their extent at the
///   consume.
typedef _ConsumeFinish<TKey> = ({
  Duration duration,
  Curve curve,
  double preTotal,
  double consumeTotal,
  ViewportSnapshot viewport,
  List<ClampCandidate<TKey>> candidates,
  Map<TKey, ({double y, double x})> settled,
  List<({TKey key, double tuck})>? clippedExits,
  List<({TKey key, int nid, int index})> unbaselined,
  List<({int nid, double extent})> joined,
});

/// A change a consume layout's measurement made to the extent of the
/// visible row [nid], whose stored extent was already a measurement, in
/// sliver scroll space. Each measurement site of
/// [RenderSliverTree.performLayout] records one for a change the scroll
/// correction does not absorb.
typedef _Remeasured = ({int nid, double change});

/// Consolidated per-ghost exit-phantom state.
///
/// - [anchor]: the visible destination row the ghost converges on (or,
///   for edge ghosts, the off-screen ancestor whose direction picked the
///   edge).
/// - [slidUp]: consume-time direction decision (`settledAnchorY <
///   baseline.y`) driving the direction-aware tuck and EXIT clip side.
/// - [edge]: live viewport edge for ghosts whose anchor was off-screen at
///   consume (painted at the edge, unclipped).
/// - [clipped]: whether the ghost carries the direction-aware EXIT clip
///   against its on-screen anchor's painted band.
///
/// `edge != null` XOR [clipped]: a ghost is either edge-painted and
/// unclipped, or anchor-painted and clipped. Holding both in one record
/// enforces that structurally instead of by cross-map convention.
class _ExitGhost<TKey> {
  _ExitGhost({
    required this.anchor,
    this.slidUp = false,
    this.edge,
    this.clipped = false,
  }) : assert(
         (edge != null) ^ clipped,
         "An exit ghost is either edge-painted (edge != null, unclipped) "
         "or anchor-painted (clipped, no edge)",
       );

  final TKey anchor;
  final bool slidUp;
  final ViewportEdge? edge;
  final bool clipped;
}

/// Render object for displaying a tree structure as a sliver.
///
/// Uses nodeId-based child storage for straightforward element management.
///
/// Implements [ReorderRenderPort]: the narrow surface
/// `TreeReorderController` binds to for drag-and-drop (row hit-testing,
/// eviction pinning, FLIP baseline staging, coordinate conversion).
class RenderSliverTree<TKey, TData> extends RenderSliver
    implements ReorderRenderPort<TKey>, TreeRenderHost<TKey> {
  /// Creates a render sliver tree.
  RenderSliverTree({
    required TreeController<TKey, TData> controller,
    int maxStickyDepth = 0,
  }) : _controller = controller,
       _maxStickyDepth = maxStickyDepth,
       _sticky = StickyHeaderComputer<TKey, TData>(
         controller: controller,
         maxStickyDepth: maxStickyDepth,
       ),
       _admission = LayoutAdmissionPolicy<TKey, TData>(controller: controller),
       _composer = SlideComposer<TKey, TData>(controller: controller) {
    // O(1) structural-offset resolver for the ghost registry's
    // `normalizeForViewport`, which runs early in a layout that consumes
    // no baseline and so reads the offsets the last layout stored
    // (bulk-aware via _structuralOffsetAt); `_reaimEdgeSlidesOnMeasurement`
    // re-aims what it decides on the tops the layout then measures. The
    // exact O(index) fallback remains for unwired registries.
    // Controller-agnostic closure: survives controller swaps.
    _composer.ghosts.structuralYOf = _structuralOffsetAt;
  }

  /// Sticky-header computation + cache. Owns every piece of state that
  /// exists solely to compute and cache sticky-header positions; see
  /// [StickyHeaderComputer].
  final StickyHeaderComputer<TKey, TData> _sticky;

  /// Cache-region admission policy for the non-bulk path of Pass 2.
  /// Stateless apart from a controller back-pointer; per-frame inputs are
  /// passed in via parameters. See [LayoutAdmissionPolicy].
  final LayoutAdmissionPolicy<TKey, TData> _admission;

  // ══════════════════════════════════════════════════════════════════════════
  // PROPERTIES
  // ══════════════════════════════════════════════════════════════════════════

  TreeController<TKey, TData> _controller;
  TreeController<TKey, TData> get controller => _controller;
  set controller(TreeController<TKey, TData> value) {
    if (_controller == value) return;
    if (attached) _controller.unregisterRenderHost(this);
    // The old controller's terms ease rows this host no longer lays out.
    _controller.clearExtentDebt(this);
    _controller = value;
    if (attached) _controller.registerRenderHost(this);
    // Pending baseline fields are keyed against the OLD controller's TKey
    // instances; consuming them against the new controller would miss
    // every key (silent no-op) at best, or, if the two controllers share
    // key identities (e.g. string keys reused), produce wrong deltas at
    // worst.
    _composer.reset();
    // Phantom-exit ghost state is also keyed by old-controller TKey.
    // String-key reuse across controllers (a common app pattern) would
    // otherwise feed garbage entries to the new controller's layout.
    _phantomExitGhosts = null;
    _phantomClipAnchors = null;
    _droppedAnchors = null;
    _clipAnchorsMigratedThisLayout = null;
    _composer.rebindController(value);
    _sticky.controller = value;
    _admission.controller = value;
    // Stale per-node caches keyed by the old controller's keys would
    // produce wrong geometry on the next layout, especially if the new
    // controller's structureGeneration happens to match the cached value
    // (fresh controllers start at 0). Reset everything that's keyed by
    // node and force a structure-change pass.
    _structureChanged = true;
    _lastStructureGeneration = -1;
    _lastVisibleNodeCount = 0;
    _lastTotalScrollExtent = 0.0;
    _animationsWereActive = false;
    // Nid-indexed arrays are sized against the old controller; reset to
    // empty and let [_ensureLayoutCapacity] regrow against the new one.
    _nodeOffsetsByNid = Float64List(0);
    _nodeExtentsByNid = Float64List(0);
    _inCacheRegionByNid = Uint8List(0);
    _writtenCacheRegionNidsLen = 0;
    _sticky.reset();
    // Bulk-only fast-path caches are visible-position-indexed; any
    // structure from the old controller is meaningless under the new one.
    _bulkCumulativesValid = false;
    _bulkCumulativesCount = 0;
    _lastBulkAnimationGeneration = -1;
    _lastBulkEstimateGeneration = -1;
    _lastFrameUsedBulkCumulatives = false;
    _admittedSlideBound = 0.0;
    // The out-of-layout findRowAtPaintedY scratch is keyed by the old
    // controller's structureGeneration; invalidate so a post-swap
    // pointer poll re-materializes against the new controller.
    _findFirstScratchCumulative = null;
    _findFirstScratchGen = -1;
    _findFirstScratchCount = 0;
    // Do NOT clear `_children`: it is keyed by user TKey, not by the
    // controller's internal nid space, so a key shared between the old
    // and new controller (e.g. the user keeps the same node identity
    // when swapping data sources) maps to the same already-adopted
    // RenderBox. Clearing the map would orphan that box (it stays
    // adopted in the parent-child relationship but vanishes from the
    // iteration map, so paint/hit-test/visitChildren skip it), and the
    // element-side update path won't re-insert it because in-place
    // widget updates don't trigger `insertRenderObjectChild`.
    //
    // Stale entries for keys that exist only under the old controller
    // are dropped at the end of the layout this marks
    // ([_evictUnretainedChildren]), whose `childManager.removeChild`
    // routes through `removeRenderObjectChild` and drops the adopted box.
    markNeedsLayout();
  }

  int _maxStickyDepth;
  @override
  int get maxStickyDepth => _maxStickyDepth;
  set maxStickyDepth(int value) {
    if (_maxStickyDepth == value) return;
    _maxStickyDepth = value;
    _sticky.maxStickyDepth = value;
    markNeedsLayout();
  }

  /// Child manager (the element) that creates/removes children.
  TreeChildManager<TKey>? childManager;

  // ══════════════════════════════════════════════════════════════════════════
  // CHILD STORAGE (nodeId-based)
  // ══════════════════════════════════════════════════════════════════════════

  /// Mounted render boxes keyed by node ID. Keyed by the stable user-level
  /// identifier rather than the controller's internal nid, because nids are
  /// recycled on node purge: a recycled nid would shadow the prior key's
  /// adopted render box until the element's GC pass runs.
  final Map<TKey, RenderBox> _children = <TKey, RenderBox>{};

  /// Count of visible nodes from last layout, used to detect structure
  /// changes.
  int _lastVisibleNodeCount = 0;

  /// Last observed structure generation from the controller.
  int _lastStructureGeneration = -1;

  /// Layout-space offsets indexed by the controller's internal nid. Slots
  /// for nids not present in [TreeController.visibleNodes] are undefined,
  /// the layout only reads from slots it just wrote this frame (or a
  /// previous frame under the stable-extent fast path), never from stale
  /// slots left by purged keys.
  ///
  /// Under the bulk-only animation fast path ([_bulkCumulativesValid] == true),
  /// only slots for cache-region nids are kept fresh; offsets for other
  /// visible nids are read on-demand from [_stableCumulative] /
  /// [_bulkFullCumulative].
  Float64List _nodeOffsetsByNid = Float64List(0);

  /// Layout-space extents indexed by the controller's internal nid.
  /// Same slot-validity invariant as [_nodeOffsetsByNid].
  Float64List _nodeExtentsByNid = Float64List(0);

  // ──────── Bulk-only animation fast path ────────
  // When a bulk animation is active AND no op-group/standalone animations
  // are active, every node's offset collapses to a simple scalar formula:
  //
  // offset(i) = _stableCumulative[i] + _bulkValueCached *
  // _bulkFullCumulative[i]
  //
  // where i is the node's position in the controller's visible order. The
  // cumulatives are indexed by visible position (NOT nid), built when the
  // bulk group's membership snapshot or a row's estimated full extent
  // changes, and remain valid as the bulk's scalar value ticks. This turns
  // the O(N)-per-frame Pass 1 walk during expandAll / collapseAll into
  // O(1).

  /// Prefix sum of stable (non-bulk-member) extents. Size = n+1 where
  /// n = visible node count at last rebuild. Valid iff [_bulkCumulativesValid].
  Float64List _stableCumulative = Float64List(0);

  /// Prefix sum of full target extents for bulk members (0 elsewhere).
  /// Size = n+1 where n = visible node count at last rebuild. Valid iff
  /// [_bulkCumulativesValid].
  Float64List _bulkFullCumulative = Float64List(0);

  /// Visible-node count at the last cumulative rebuild.
  int _bulkCumulativesCount = 0;

  /// Whether [_stableCumulative] / [_bulkFullCumulative] match the current
  /// visible order
  /// and bulk group membership.
  bool _bulkCumulativesValid = false;

  /// Last observed [TreeController.bulkAnimationGeneration] at cumulative
  /// rebuild.
  int _lastBulkAnimationGeneration = -1;

  /// Last observed [TreeControllerInternals.estimatedExtentGeneration] at
  /// cumulative rebuild. The cumulatives sum estimated full extents, so a
  /// measurement that changes one makes them stale, whichever tree on the
  /// controller made it, and even when it leaves the row's current extent
  /// as it was, as measuring a bulk member at value 0 does.
  int _lastBulkEstimateGeneration = -1;

  /// Cached bulk animation value for the current frame, to avoid
  /// repeatedly reading it from the controller during inner loops.
  double _bulkValueCached = 0.0;

  /// True when the last [_rebuildBulkCumulatives] pass saw a NON-member
  /// row whose full extent measures exactly 0.0. The collapse admission
  /// phase's survivor hop finds the next non-member by looking for the
  /// first index where [_stableCumulative] grows, which a zero-extent
  /// survivor never makes it do, so when this flag is set that phase falls
  /// back to a linear scan. Valid iff [_bulkCumulativesValid].
  bool _bulkHasZeroExtentNonMember = false;

  /// Whether the previous frame ran the bulk-only fast path. Used to
  /// force a full Pass 1 walk on the frame we exit fast path, because
  /// during the fast path only cache-region nid slots are fresh.
  bool _lastFrameUsedBulkCumulatives = false;

  /// One-shot cumulative offset buffer used by `_findFirstVisibleIndex`
  /// when called outside layout after a bulk-only frame, where
  /// `_nodeOffsetsByNid` is fresh only for the cache region. Cached
  /// across calls keyed by `(structureGeneration, !hasActiveAnimations)`:
  /// while animations are in flight, extents tick every frame but
  /// `structureGeneration` doesn't, so the cache must be re-materialized
  /// each call instead of trusting an animation-frame snapshot.
  Float64List? _findFirstScratchCumulative;
  int _findFirstScratchGen = -1;
  int _findFirstScratchCount = 0;

  /// Rebuilds [_stableCumulative] and [_bulkFullCumulative] from the current
  /// visible
  /// order and bulk group membership. O(N) but amortized across many
  /// frames of a bulk animation.
  ///
  /// Reads the per-key bulk membership through [bulkData] (a single
  /// snapshot fetched once at the start of the frame) so the inner loop
  /// avoids the four-getter tax on the controller surface.
  void _rebuildBulkCumulatives(
    List<TKey> visibleNodes,
    BulkAnimationData<TKey> bulkData,
  ) {
    debugBulkCumulativeRebuildCount++;
    final n = visibleNodes.length;
    if (_stableCumulative.length < n + 1) {
      final newLen = math.max(
        n + 1,
        math.max(16, _stableCumulative.length * 2),
      );
      _stableCumulative = Float64List(newLen);
      _bulkFullCumulative = Float64List(newLen);
    }
    double sStable = 0.0;
    double sBulkFull = 0.0;
    bool hasZeroExtentNonMember = false;
    _stableCumulative[0] = 0.0;
    _bulkFullCumulative[0] = 0.0;
    // Read nids straight from the order buffer to skip the
    // [TKey] to nid hash inside this O(N)-per-frame loop. Membership
    // check goes through the snapshot's nid-keyed mirror (Uint8List read).
    final orderNids = controller.orderNidsView;
    for (int i = 0; i < n; i++) {
      final nid = orderNids[i];
      final full = controller.getEstimatedExtentNid(nid);
      if (bulkData.containsMemberNid(nid)) {
        sBulkFull += full;
      } else {
        // Non-bulk nodes are stable during bulk-only frames (gated by
        // !hasOpGroupAnimations at entry), so their full extent equals
        // their current extent.
        if (full == 0.0) {
          hasZeroExtentNonMember = true;
        }
        sStable += full;
      }
      _stableCumulative[i + 1] = sStable;
      _bulkFullCumulative[i + 1] = sBulkFull;
    }
    _bulkCumulativesCount = n;
    _bulkHasZeroExtentNonMember = hasZeroExtentNonMember;
    _bulkCumulativesValid = true;
  }

  /// Offset at visible index [i] under the bulk-only fast path.
  /// Caller is responsible for ensuring [_bulkCumulativesValid] is true.
  double _offsetAtVisibleIndex(int i) {
    return _stableCumulative[i] + _bulkValueCached * _bulkFullCumulative[i];
  }

  /// Structural offset of visible index [i] (with `nid == orderNids[i]`),
  /// readable on ANY frame: under the bulk-only fast path the per-nid
  /// offset slots are stale for off-cache nids, so derive from the
  /// position-indexed cumulatives instead. Used by the bounded paint /
  /// hit-test iteration, which needs a monotonic offset for its break
  /// condition.
  double _structuralOffsetAt(int i, int nid) {
    return _bulkCumulativesValid
        ? _offsetAtVisibleIndex(i)
        : _nodeOffsetsByNid[nid];
  }

  /// Materializes (or reuses) the one-shot fresh structural cumulative
  /// used whenever the bulk cumulatives are no longer the live authority
  /// but the per-nid arrays never got a full refresh either. Two callers,
  /// two windows: [_findFirstVisibleIndex] for out-of-layout reads that
  /// arrive after a bulk frame (e.g. `findRowAtPaintedY` at gesture time,
  /// before the next layout's full walk refreshes the arrays), and
  /// [_stickyFreshOffsetAt] for mid-bulk fall-off LAYOUT frames (a
  /// measured extent diverged and the fast path was dropped mid-frame).
  /// Extracted from [_findFirstVisibleIndex]'s slow path so the sticky
  /// probe reads the SAME authority its candidate resolution used.
  /// Cached by structureGeneration only when no animation is in flight;
  /// animating frames re-materialize per call.
  Float64List _ensureFindFirstScratchCumulative() {
    final n = _controller.visibleNodeCount;
    final gen = _controller.structureGeneration;
    final canCache = !_controller.hasActiveAnimations;
    final cumulativeFresh =
        canCache &&
        _findFirstScratchGen == gen &&
        _findFirstScratchCount == n &&
        _findFirstScratchCumulative != null &&
        _findFirstScratchCumulative!.length >= n + 1;
    if (!cumulativeFresh) {
      if (_findFirstScratchCumulative == null ||
          _findFirstScratchCumulative!.length < n + 1) {
        _findFirstScratchCumulative = Float64List(n + 1);
      }
      final cum = _findFirstScratchCumulative!;
      final orderNids = _controller.orderNidsView;
      double acc = 0.0;
      cum[0] = 0.0;
      for (int i = 0; i < n; i++) {
        acc += _controller.getCurrentExtentNid(orderNids[i]);
        cum[i + 1] = acc;
      }
      if (canCache) {
        _findFirstScratchGen = gen;
        _findFirstScratchCount = n;
      } else {
        // Don't mark valid: next call (likely still mid-animation)
        // must re-materialize against the new extents.
        _findFirstScratchGen = -1;
        _findFirstScratchCount = 0;
      }
    }
    return _findFirstScratchCumulative!;
  }

  /// The sticky probe's fresh offset authority, or null when the per-nid
  /// arrays are it. Three states, mirroring [_findFirstVisibleIndex]:
  /// live bulk cumulatives; the one-shot fresh cumulative on mid-bulk
  /// fall-off frames (a measured extent diverged and
  /// [_materializeBulkStaleExtents] dropped the fast path, leaving
  /// pre-cache-region slots stale); or null on ordinary non-bulk frames.
  /// The bulk-EXIT layout frame never reaches the middle state here: Pass
  /// 1's full-walk branch refreshes every slot and clears
  /// [_lastFrameUsedBulkCumulatives] before the sticky compute runs, so
  /// this getter returns null there and the arrays are correct. (The
  /// shared scratch's bulk-exit duty belongs to
  /// [_findFirstVisibleIndex]'s OUT-OF-LAYOUT callers; this getter is
  /// only read from `performLayout`.)
  /// Candidate SELECTION resolves through [_findFirstVisibleIndex], so
  /// handing the probe the same source keeps selection and geometry in
  /// agreement on every frame. See `sticky_bulk_stale_offset_test.dart`.
  double Function(int visibleIndex)? get _stickyFreshOffsetAt {
    if (_bulkCumulativesValid) {
      return _offsetAtVisibleIndex;
    }
    if (_lastFrameUsedBulkCumulatives) {
      final cum = _ensureFindFirstScratchCumulative();
      return (int i) => cum[i];
    }
    return null;
  }

  /// Flags indexed by nid: non-zero iff the node was ADMITTED this layout,
  /// which by construction also means its [_nodeOffsetsByNid] and
  /// [_nodeExtentsByNid] slots were written this layout. Admission sets the
  /// flag, appends the nid to [_writtenCacheRegionNids] and writes both
  /// slots at ONE site (the `onCacheRegionAdmit` callback), so the three
  /// cannot disagree. Cleared sparsely at the start of Pass 2 each layout
  /// (via [_writtenCacheRegionNids]).
  ///
  /// This is the only membership and freshness test in the layout. The
  /// admission range `[cacheStartIndex, cacheEndIndex)` is an iteration
  /// bound: it holds rows that were iterated but not admitted, and under a
  /// bulk collapse whole spans that were never visited.
  Uint8List _inCacheRegionByNid = Uint8List(0);

  /// Nids written into [_inCacheRegionByNid], in ascending visible-index
  /// order. Two jobs. Across frames it drives the sparse clear at the start
  /// of each Pass 2, zeroing only the slots actually dirtied avoids an
  /// O(nidCapacity) memset on every layout. Within the frame it is the ONLY
  /// enumeration of the admitted rows: the create loop, the measurement
  /// loop and the post-recompute parentData rewrite all iterate it rather
  /// than `[cacheStartIndex, cacheEndIndex)`, which after the bulk
  /// collapse's prefix hop can be orders of magnitude wider than the
  /// admitted set (200k rows in the bound, 35 admitted).
  ///
  /// Ascending order is load-bearing, not incidental: the measurement loop
  /// takes the first tracked entry whose extent changed as its
  /// lowest-index changed row, which is what lets it recover a visible
  /// index once per layout instead of once per row.
  ///
  /// Mirrors the pattern used by `_writtenStickyNids` in
  /// [StickyHeaderComputer]. Backed by an [Int32List] with explicit length
  /// tracking ([_writtenCacheRegionNidsLen]) so per-frame appends don't box
  /// ints. Capacity is bounded by the cache region size (about one viewport
  /// of rows), grown by doubling when exceeded.
  Int32List _writtenCacheRegionNids = Int32List(64);
  int _writtenCacheRegionNidsLen = 0;

  /// Number of nids in [_writtenCacheRegionNids]. Exposed for tests that
  /// verify the sparse-clear bound is `O(viewport)`, not `O(nidCapacity)`.
  @visibleForTesting
  int get debugWrittenCacheRegionNidCount => _writtenCacheRegionNidsLen;

  /// Non-bulk admit callback: the per-nid slots were written by Pass 1 on
  /// this arm (or carried forward under `offsetsAuthoritative`), so
  /// admission only appends the sparse track. The visible index is unused.
  void _admitNonBulk(int nid, int visibleIndex) {
    _writeCacheRegionNid(nid);
  }

  /// Appends [nid] to [_writtenCacheRegionNids], doubling capacity when full.
  void _writeCacheRegionNid(int nid) {
    if (_writtenCacheRegionNidsLen == _writtenCacheRegionNids.length) {
      final grown = Int32List(_writtenCacheRegionNids.length * 2);
      grown.setRange(0, _writtenCacheRegionNidsLen, _writtenCacheRegionNids);
      _writtenCacheRegionNids = grown;
    }
    _writtenCacheRegionNids[_writtenCacheRegionNidsLen++] = nid;
  }

  /// The rows [_lowestPaintedBottom] read in the last layout. Reset at the
  /// top of `performLayout`; read by tests through
  /// `RenderSliverTreeTestSeams.debugLastPaintedBottomVisitCount`.
  int _debugPaintedBottomVisits = 0;

  /// Iteration count of the post-sticky parentData refresh loop on the
  /// last layout. Reset at the top of `performLayout`. The loop iterates
  /// `_children.keys` exactly once, before the layout's eviction, so this
  /// counter is bounded by `_children.length` as the loop finds it, which
  /// that eviction may then reduce: verified by
  /// `test/sliver_tree/parent_data_refresh_iteration_test.dart`.
  /// Diagnostic only; no runtime invariant is enforced by this field.
  @visibleForTesting
  int debugLastParentDataRefreshIterationCount = 0;

  /// Number of O(N_visible) structural-cumulative builds performed by the
  /// off-cache parentData refresh during the last layout. Zero on the
  /// common scroll frame (every mounted child in-cache); at most one per
  /// layout otherwise. Reset alongside
  /// [debugLastParentDataRefreshIterationCount].
  int debugLastParentDataCumulativeBuilds = 0;

  /// Main-loop iterations of the last paint's Pass A. Bounded by the
  /// viewport-intersecting index range (plus or minus the slide overreach), NOT
  /// by the
  /// total visible count, below-viewport rows must not pay a per-frame
  /// sticky check + hash probe each.
  int debugLastPaintIterationCount = 0;

  /// Phase-2 loop iterations of the last [hitTestChildren] call. Same
  /// bound as [debugLastPaintIterationCount], per pointer event.
  int debugLastHitTestIterationCount = 0;

  /// In-flow loop iterations of the last [visitChildrenForSemantics]
  /// call. Bounded by the mounted-children count, not the visible count.
  int debugLastSemanticsIterationCount = 0;

  /// Lifetime count of `_rebuildBulkCumulatives` calls. Perf oracle for the
  /// bulk-only fast path: a bulk animation whose rows do not change height
  /// must build the cumulatives ONCE, not once per frame.
  @visibleForTesting
  int debugBulkCumulativeRebuildCount = 0;

  /// Force-created sticky rows whose written `parentData.layoutOffset`
  /// disagreed with the frame's structural authority
  /// ([_structuralOffsetAt]) at the moment of the write. MUST be 0 on
  /// every layout: the sticky block writes that authority, and this
  /// write is the one place in `performLayout` that used to read a raw
  /// `_nodeOffsetsByNid` slot for a nid the frame never wrote. Reset at
  /// the top of `performLayout`.
  @visibleForTesting
  int debugStickyOffsetAuthorityMismatchCount = 0;

  /// Running count of rows visited by the sticky subtree-bottom fallback
  /// walk (L25.3); see `StickyHeaderComputer.debugFallbackIterationCount`.
  int get debugStickyFallbackIterationCount =>
      _sticky.debugFallbackIterationCount;

  /// Lifetime count of [performLayout] invocations. Perf oracle for
  /// slide-only paint routing: a pure FLIP slide must lay out only on its
  /// install and settle frames.
  int debugPerformLayoutCount = 0;

  /// Lifetime count of [snapshotVisibleOffsets] calls. Perf oracle for
  /// the first-wins baseline: K animated mutations in one frame must
  /// produce exactly ONE staging snapshot, not K of them, because the
  /// slot keeps only the first. The walk is O(visible) with a map entry
  /// and a key hash per row, so the discarded ones were the dominant
  /// cost of a batched reparent.
  int debugSnapshotVisibleOffsetsCount = 0;

  /// Number of live entries in `_phantomExitGhosts`. Exposed for tests
  /// that verify phantom-exit cleanup (paint purity, controller swap,
  /// per-layout pruning). Zero when the map is null.
  @visibleForTesting
  int get debugPhantomExitGhostCount =>
      _phantomExitGhosts == null ? 0 : _phantomExitGhosts!.length;

  /// Number of live entries in the slide composer's ghost registry.
  /// Forwarded for tests that verify ghost-registry pruning behavior.
  @visibleForTesting
  int get debugComposerGhostCount =>
      // ignore: invalid_use_of_visible_for_testing_member
      _composer.debugGhostEntryCount;

  /// Number of mounted child RenderBoxes in `_children`. Used by
  /// `parent_data_refresh_iteration_test.dart` to assert
  /// [debugLastParentDataRefreshIterationCount] stays bounded by this
  /// count.
  @visibleForTesting
  int get debugChildCount => _children.length;

  /// The sticky headers computed by the most recent layout, root to leaf.
  /// Read-only view for tests that need to assert which rows are pinned and
  /// where, rather than inferring it from painted geometry.
  @visibleForTesting
  List<StickyHeaderInfo<TKey>> get debugStickyHeaders => _sticky.headers;

  /// Keys that Pass B ACTUALLY painted this frame.
  ///
  /// Separate from [debugStickyHeaders] because being in the sticky set is
  /// not the same as being painted: Pass B independently skips a header with
  /// no mounted child, or one pushed past `paintExtent`.
  ///
  /// This is the only honest way to test sticky painting from a widget test.
  /// `tester.getRect` cannot do it: [applyPaintTransform] and
  /// [childMainAxisPosition] both return the pinned band for ANY member of
  /// the sticky set, so a header that Pass B skipped still reports
  /// `top == pinnedY` and a test asserting on geometry alone would pass
  /// while the row is invisible.
  ///
  /// LIFETIME CONTRACT: mirrors [debugLastPhantomGhostPaint]. Cleared at the
  /// top of every `paint()` under an `assert`, so release builds skip the
  /// churn entirely, and written only for headers that reach `paintChild`.
  /// Never read by production code.
  @visibleForTesting
  final Set<TKey> debugLastPaintedStickyKeys = <TKey>{};

  /// The band each key in [debugLastPaintedStickyKeys] was painted in, in
  /// sliver PAINT space (NOT offset by the paint `offset`), after Pass B's
  /// top and bottom cuts.
  ///
  /// Same contract and lifetime as [debugLastPaintedStickyKeys], written
  /// and cleared beside it, and key-consistent with it by construction. A
  /// test MUST therefore gate every read on that set and MUST NOT
  /// non-null-deref a key merely because [debugStickyHeaders] lists it,
  /// the rule [debugLastPhantomGhostPaint] states above.
  @visibleForTesting
  final Map<TKey, Rect> debugLastPaintedStickyBands = <TKey, Rect>{};

  /// Grows all nid-indexed layout arrays to match the controller's current
  /// nid capacity. Doubles on each realloc so amortized growth is O(1)
  /// per node insertion.
  void _ensureLayoutCapacity() {
    final needed = _controller.nidCapacity;
    if (needed <= _nodeOffsetsByNid.length) return;
    int cap = _nodeOffsetsByNid.isEmpty ? 16 : _nodeOffsetsByNid.length;
    while (cap < needed) {
      cap *= 2;
    }
    final newOffsets = Float64List(cap);
    newOffsets.setRange(0, _nodeOffsetsByNid.length, _nodeOffsetsByNid);
    _nodeOffsetsByNid = newOffsets;
    final newExtents = Float64List(cap);
    newExtents.setRange(0, _nodeExtentsByNid.length, _nodeExtentsByNid);
    _nodeExtentsByNid = newExtents;
    final newCacheFlags = Uint8List(cap);
    newCacheFlags.setRange(0, _inCacheRegionByNid.length, _inCacheRegionByNid);
    _inCacheRegionByNid = newCacheFlags;
    _sticky.resizeForCapacity(cap);
  }

  /// Whether structure changed since last layout.
  bool _structureChanged = true;

  /// Cached total scroll extent from the last Pass 1 run.
  double _lastTotalScrollExtent = 0.0;

  /// Whether animations were active in the previous frame.
  /// Used to ensure one final Pass 1 runs after animation settles so that
  /// extents snapshot the final (progress=1) values.
  bool _animationsWereActive = false;

  /// Scroll-correction epsilon: offsets are a Float64 prefix sum over up
  /// to 1e5 rows, so a tolerance in the 1e-10 class would let float
  /// drift emit corrections forever against the viewport's cycle cap.
  static const double _kScrollCorrectionEpsilon = 0.01;

  /// How far, in pixels, the extent a standalone animation started from
  /// may be from a row's staged extent for [_stagedTopsAfterTicks] to take
  /// it as started from that extent: the two are read through different
  /// paths of the same arithmetic, while a mutation that changes the
  /// extent at once moves it by far more.
  static const double _kExtentStartTolerance = 1e-6;

  /// Corrections emitted in the current frame, spent against
  /// [_kMaxCorrectionsPerFrame]. The budget is load-bearing, not
  /// defensive: a leading band of rows SHORTER than the estimate yields a
  /// negative correction that exposes a fresh unmeasured band each cycle,
  /// which without a budget outgrows the viewport's ten-cycle cap.
  ///
  /// A layout that finds the budget spent does not record the
  /// measurements that would need a correction: `canCorrectScroll` in
  /// [performLayout] holds them back, so the residual stays owed rather
  /// than lost, and [_scheduleCorrectionFollowUp] asks for the next
  /// frame's layout, which measures those rows again under a fresh budget.
  /// Each correction consumes real over-estimate, so the residual
  /// converges over frames.
  ///
  /// Reset at the end of a layout that emitted no correction and held
  /// nothing back for the budget, which is where the frame's layout
  /// settles: the viewport re-runs layout after a correction and stops
  /// only when one returns without one. A layout that held back for the
  /// budget leaves it spent, so a re-run in the same frame holds back
  /// too, and the follow-up's post-frame callback resets it. Deliberately
  /// no frame identity: `currentFrameTimeStamp` does not advance across a
  /// `tester.pump()` with no duration, and the scheduler exposes no public
  /// frame counter.
  int _correctionsThisFrame = 0;
  static const int _kMaxCorrectionsPerFrame = 2;

  /// Asks for one more layout, on the next frame and under a fresh
  /// correction budget, to record and correct the measurements a layout
  /// held back because this frame's budget was spent: a viewport whose
  /// dimensions did not change schedules no further layout on its own.
  void _scheduleCorrectionFollowUp() {
    SchedulerBinding.instance.ensureVisualUpdate();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _correctionsThisFrame = 0;
      if (attached) {
        markNeedsLayout();
      }
    });
  }

  /// Marks the tree structure as changed, clears layout caches, and
  /// requests a new layout pass.
  ///
  /// Called by the element during hot reload to ensure children are
  /// recreated with the new `nodeBuilder`.
  void markStructureChanged() {
    _structureChanged = true;
    _sticky.dirty = true;
    markNeedsLayout();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // FLIP slide baseline: set by a caller (typically TreeReorderController)
  // BEFORE it mutates the controller. The next [performLayout] consumes the
  // baseline IN-FRAME: it takes a second snapshot after the new offsets have
  // been computed and calls [TreeController.animateSlideFromOffsets] so the
  // paint pass of the SAME frame renders rows at their prior painted position
  // (slide at progress 0), avoiding the one-frame "jump to new position,
  // then slide back to old" flicker that a post-frame callback would produce.
  // ──────────────────────────────────────────────────────────────────────────

  /// Slide-pipeline composer: owns the pending FLIP baseline slot and
  /// the active edge-ghost registry. Render holds the facade and reads
  /// ghost paint bases through it via [GhostBaseResolver]. See
  /// `_slide_composer.dart`.
  final SlideComposer<TKey, TData> _composer;

  /// Tracks rows whose slide was installed from a phantom anchor (a
  /// previously-hidden node now reparented into a visible position) AND
  /// whose anchor was on-screen at install time. Each such row needs a
  /// direction-aware clip during paint so the anchor visually occludes
  /// the emerging row's overlap region, the "slides out from behind
  /// the parent" effect.
  ///
  /// Maps emerging key to anchor key. Used by `_paintRow` to look up the
  /// anchor's current painted bounds (which may have shifted if the
  /// anchor itself is sliding) and clip accordingly.
  ///
  /// Cleared at the start of each baseline consumption, no entries
  /// persist across slide cycles. An entry whose slide has settled
  /// (its slide delta at 0) is effectively a no-op (clip excludes nothing
  /// because the row no longer overlaps the anchor) so lazy cleanup
  /// is safe.
  ///
  /// ENTRY-phantom entries only: a re-promoted exit ghost's clip MIGRATES
  /// into this map when Step 0a drops its ghost record (the emerging row
  /// keeps its clip until its slide settles); exit ghosts otherwise carry
  /// their clip inside [_phantomExitGhosts]' consolidated records.
  Map<TKey, TKey>? _phantomClipAnchors;

  /// Keys whose EXIT clip Step 0a ([_pruneSettledPhantomExitGhosts])
  /// moved into [_phantomClipAnchors] during the current layout. A
  /// re-promoted ADJACENT ghost has no slide of its own until this
  /// layout's consume composes one from where the ghost was painted, so
  /// the consume's own-slide clip prune must not judge these keys by their
  /// delta before that install. Step 0a resets the set at the start of
  /// every layout.
  Set<TKey>? _clipAnchorsMigratedThisLayout;

  /// The entry anchors that a consume found pending deletion: a folded
  /// parent the batch dropped while the rows it hid became visible. Each
  /// holds the anchor's painted top at staging (sliver scroll space) and
  /// its extent at the consume, the box it stood in.
  ///
  /// While a record exists, [_droppedAnchorDelta] keeps the anchor's slot
  /// from leaving that box, and [_resolvePhantomAnchorBounds] hides the
  /// revealed rows behind the anchor's painted part. Written once per
  /// anchor at the consume, released by [_pruneDroppedAnchors], and
  /// cleared with [_phantomClipAnchors].
  ///
  /// The part shrinks on the enterExit family and the rows slide on the
  /// batch's spec, so the rows hide only behind what the parent still
  /// paints: under a faster enterExit they show as it shrinks away, and a
  /// zero enterExit frees the parent at once, leaving no record, so they
  /// paint from the applying frame.
  Map<TKey, ({double top, double extent})>? _droppedAnchors;

  /// Consolidated exit-ghost state: one [_ExitGhost] record per hidden
  /// ghost row, so the anchor, direction flag, edge and clip flag can
  /// never fall out of lockstep, and the `edge != null` XOR `clipped`
  /// mutex is asserted in the record's constructor.
  ///
  /// Tracks rows that were visible at staging time but are now hidden
  /// (reparented under a collapsed parent). Each such "ghost" row needs:
  ///   1. Its render box retained past the visible-order purge
  ///      ([isNodeRetained]).
  ///   2. A separate paint pass (Pass A.5), the standard pass iterates
  ///      visibleNodes, which excludes ghosts. An anchor-clipped ghost
  ///      paints at the anchor's SETTLED top (structural plus the
  ///      anchor's HELD preview offset, EXCLUDING its FLIP delta, minus
  ///      the direction-aware tuck; see
  ///      [_exitGhostPaintedBaseScrollSpace]) plus its own COMPOSED slide
  ///      delta; an edge ghost paints at the LIVE viewport edge (Pass
  ///      A.6's model).
  ///   3. For on-screen anchors, a direction-aware EXIT clip
  ///      ([_ExitGhost.clipped]) so the row visually disappears INTO the
  ///      destination header; edge ghosts have no on-screen band to clip
  ///      against.
  ///
  /// Written ONCE at consume (single-writer), reaped by Step 0a
  /// ([_pruneSettledPhantomExitGhosts]) under the dual settle criterion
  /// (ghost AND anchor at rest, FLIP-only: a HELD make-room preview
  /// offset does not keep a record alive), on key free, and on
  /// re-promotion to visibility. The consume's own layout reaps, by the
  /// same criterion, a record its slides left without motion
  /// ([_finishConsumedBaseline]), so a row hidden with nothing to slide
  /// loses its element in that layout's eviction.
  Map<TKey, _ExitGhost<TKey>>? _phantomExitGhosts;

  /// Debug-only, paint-time-only capture of each EXIT phantom ghost's
  /// painted geometry, the oracle for the far-overhang occlusion tests.
  /// Records, per ghost key:
  ///  - `ghostRect`: the ghost's painted rect in sliver PAINT space (NOT
  ///    offset by the paint `offset`, so a test can compare it directly
  ///    against `anchorBand`).
  ///  - `clipRect`: the EXIT clip rect the render pushed this frame
  ///    (sliver paint space), or null when no clip was applied.
  ///  - `anchorBand`: the destination header's PAINTED band this frame.
  ///
  /// LIFETIME CONTRACT: cleared at the top of every `paint()` and
  /// written ONLY for a ghost carrying a live FLIP delta this frame,
  /// its own or its anchor's (Pass A.5 `continue`s a settled ghost
  /// before the write, and that gate is FLIP-only). It is therefore
  /// EMPTY on any frame with no such ghost, including the settle frame,
  /// after `_pruneSettledPhantomExitGhosts` reaps the ghost. A ghost
  /// displaced only by a HELD make-room preview is absent for the same
  /// reason: it has already been reaped. A test MUST `containsKey`-guard every read and MUST NOT
  /// non-null-deref a key on the settle frame (it would throw). Never
  /// read by production code; cannot perturb layout, distance, or
  /// hit-testing.
  @visibleForTesting
  final Map<TKey, ({Rect ghostRect, Rect? clipRect, Rect anchorBand})>
  debugLastPhantomGhostPaint = {};

  // Edge-ghost storage and lifecycle now live in `_composer.ghosts`
  // (`GhostRegistry`). Render-side reads go through `_composer.baseFor`
  // or `_composer.ghosts.entryFor` / `_composer.hasGhosts`; writes go
  // through the registry's lifecycle methods called from the consume
  // path and the pre-Pass-1 scroll-changed branch.

  /// Last-observed `constraints.scrollOffset`, captured at the end of
  /// every `performLayout`. Drives the pre-Pass-1 scroll-changed branch,
  /// which detects scroll movement between layouts (mutation-less
  /// re-paints) so active edge ghosts can be re-promoted when the user
  /// scrolls toward their structural destination during the slide.
  ///
  /// `double.nan` initially (first layout has no previous to compare).
  double _lastObservedScrollOffset = double.nan;

  double _admittedSlideBound = 0.0;

  /// Each visible row's structural top (sliver scroll space) as the last
  /// baseline consume's snapshot placed it, by visible index, before the
  /// layout measured anything. Written by that snapshot and read by the
  /// same layout's [_finishConsumedBaseline]; grows by replacement and
  /// never shrinks.
  Float64List _consumeStructuralScratch = Float64List(0);

  /// The composed slide bound the last [performLayout] widened its
  /// admission window by.
  ///
  /// **Internal contract**: read by [SliverTreeElement] on animation
  /// ticks. A paint-only tick whose current bound exceeds this one may
  /// be painting rows from structural positions the last layout did not
  /// admit, so it needs a layout rather than a repaint; a tick within
  /// it is genuinely paint-only. Same class of element-to-render
  /// contract as [TreeController.takePendingPhantomAnchors]; external
  /// callers should not depend on it.
  double get admittedSlideBound => _admittedSlideBound;

  /// [TreeRenderHost] entry point: the controller's host registry calls
  /// this to stage a FLIP baseline. The render object registers ITSELF
  /// on attach and on controller swap, so identity in the registry `Set`
  /// is the render object.
  @override
  bool stageSlideBaseline({required Duration duration, required Curve curve}) {
    // Mirror beginSlideBaseline's geometry guard so the bool return
    // contract reflects "host could participate at all."
    if (geometry == null) return false;
    beginSlideBaseline(duration: duration, curve: curve);
    return true;
  }

  /// Captures the current painted offsets so the next [performLayout] can
  /// install a FLIP slide from them to the post-mutation offsets.
  ///
  /// Call this BEFORE invoking a structural mutation on the controller
  /// (`reorderRoots`, `reorderChildren`, `moveNode`). Calling it after
  /// the mutation would capture the already-new offsets and produce a
  /// zero-delta (no visible slide).
  ///
  /// **First-wins semantic:** if a baseline is already pending this frame
  /// (from a prior call by any entry path, host fan-out OR a direct
  /// caller like the reorder controller), this call is a no-op. The first
  /// stage captured the truly-painted positions; subsequent stages would
  /// read already-mutated controller state and produce wrong deltas for
  /// rows touched by earlier same-frame calls.
  ///
  /// **Caller contract:** every successful stage MUST be followed by a
  /// structural mutation that triggers a layout pass in the same frame
  /// (or via a microtask before the next frame). Otherwise the staged
  /// baseline stays pending and blocks all subsequent stages until some
  /// other layout-triggering mutation flushes it.
  ///
  /// **Internal contract**: intended for the reorder controller and
  /// the controller's host fan-out. External callers should not invoke
  /// this directly.
  @override
  void beginSlideBaseline({
    required Duration duration,
    required Curve curve,
    Map<TKey, ({double y, double? x})>? baselineOverrides,
  }) {
    // Not-laid-out guard: snapshotVisibleOffsets walks visible rows
    // accumulating extents from controller state. Before first layout,
    // those extents fall through to defaultExtent and the snapshot is
    // fictitious. Silently no-op rather than stage a garbage baseline.
    if (geometry == null) return;
    // First-wins, asked BEFORE the snapshot rather than after it. The
    // slot refuses a second stage in the same cycle, so the O(visible)
    // walk and its map (one entry and one key hash per row) below would
    // be computed only to be discarded. K animated mutations in one
    // frame are routine (a batched reparent, a sync diff), and paying
    // K snapshots for one baseline was the dominant cost of such a
    // batch. Pinned by `slide_baseline_first_wins_cost_test.dart`.
    if (_composer.isBaselineStaged) {
      return;
    }
    final snapshot = _snapshotVisibleOffsetsWithExtent(
      recordExtents: true,
      recordBases: true,
    );
    final offsets = snapshot.offsets;
    final bases = snapshot.bases;
    Set<TKey>? fixed;
    // Per-key overrides (proxy drop-settle): the consume path installs
    // the FLIP from these positions instead of the painted ones. Only
    // keys already in the snapshot participate: an absent key has no
    // "current" to diff against. A null x preserves the snapshot's
    // captured cross offset (which includes any in-flight x slide, so
    // recomputing it from the structural indent here would be wrong):
    // the y-only semantics of sessions with no proxy cross-offset
    // source.
    // An override is a position in sliver scroll space, whatever base
    // the snapshot took for the key.
    if (baselineOverrides != null) {
      for (final entry in baselineOverrides.entries) {
        final existing = offsets[entry.key];
        if (existing != null) {
          offsets[entry.key] = (
            y: entry.value.y,
            x: entry.value.x ?? existing.x,
          );
          bases?.remove(entry.key);
          (fixed ??= <TKey>{}).add(entry.key);
        }
      }
    }
    // First-wins is enforced by SlideBaselineSlot.stage's bool return.
    final staged = _composer.baselineSlot.stage(
      offsets: offsets,
      duration: duration,
      curve: curve,
      stagedExtents: snapshot.extents!,
      stagedNids: snapshot.nids!,
      stagedMeasured: snapshot.measured!,
      bases: bases == null || bases.isEmpty ? null : bases,
      slides: controller.captureFlipSlides(),
      previews: controller.captureHeldPreviews(),
      extentAnimations: snapshot.animating == null
          ? null
          : controller.captureExtentAnimations(snapshot.animating!),
      fixed: fixed,
    );
    if (staged) {
      _scheduleBaselineExpiry(_composer.baselineSlot.pendingStamp);
    }
  }

  /// Whether a FLIP baseline is currently staged and unconsumed. Debug
  /// surface for tests pinning the baseline expiry backstop.
  bool get debugSlideBaselineStaged => _composer.baselineSlot.isStaged;

  /// Backstop for the stage-without-mutation protocol violation.
  ///
  /// The caller contract says every successful stage is followed by a
  /// layout-triggering mutation in the same frame (or via a microtask
  /// before the next frame). In every compliant flow, the next frame's
  /// layout consumes the baseline BEFORE post-frame callbacks run, so a
  /// baseline still pending at post-frame time was abandoned, and under
  /// first-wins staging it would silently block every subsequent slide
  /// stage until an unrelated layout flushed it. Discard it (all build
  /// modes) and report loudly (debug builds only). The stamp keys the
  /// discard to exactly this stage: consume / reset (controller swap) /
  /// re-stage all invalidate it.
  void _scheduleBaselineExpiry(int stamp) {
    // ensureVisualUpdate: addPostFrameCallback does NOT schedule a frame,
    // and the violation case by definition schedules none itself, the
    // check would otherwise wait for an arbitrarily-later frame. In the
    // compliant flow the same-frame mutation already scheduled one, so
    // this is a no-op there.
    SchedulerBinding.instance.ensureVisualUpdate();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_composer.baselineSlot.discardIfStale(stamp)) {
        return;
      }
      assert(() {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: FlutterError(
              "A FLIP slide baseline was staged via beginSlideBaseline but "
              "no structural mutation followed in the same frame, so no "
              "layout pass consumed it. The stale baseline has been "
              "discarded (it would otherwise block every subsequent slide "
              "stage — first-wins). Fix the caller: every successful stage "
              "must be followed by a layout-triggering mutation.",
            ),
            library: "widgets_extended",
            context: ErrorDescription(
              "during the slide-baseline staging protocol check",
            ),
          ),
        );
        return true;
      }());
    });
  }

  /// The structural top of each row a slide baseline's stage placed, by
  /// visible index, from [stagedExtents], with each row whose extent only
  /// the ticker has moved since the stage taken at its extent now; null
  /// when no such row's extent changed. Those rows are each row an extent
  /// animation of [animations] that only the ticker has moved since the
  /// stage runs on, to its end included, and each row at its stage index
  /// (by [stagedNids]) whose extent a standalone animation governs that
  /// started from its staged extent, such as one a mutation since the stage
  /// installed in place of the row's animation or on a row that did not
  /// animate. A standalone animation needs that second rule because the
  /// standalone ticker, when already running, advances an animation
  /// installed between frames in the next frame's tick, while a controller
  /// started between frames reads zero elapsed time in its first tick. A
  /// row a move has taken from its stage index counts as the stage saw it,
  /// so that the rows it passes start where they were drawn, and so does
  /// one whose animation started from another extent, as an insert after a
  /// removal does. The tops are summed as [_snapshotVisibleOffsetsWithExtent]
  /// sums them, from 0 in visible order, so a row with the same rows above
  /// it, at the same extents, gets exactly the top this layout gives it.
  Float64List? _stagedTopsAfterTicks(
    Float64List stagedExtents,
    Int32List stagedNids,
    ExtentCapture? animations,
  ) {
    Float64List? tops;
    void countNow(int index, double extent) {
      if (extent != stagedExtents[index]) {
        (tops ??= Float64List.fromList(stagedExtents))[index] = extent;
      }
    }

    if (animations != null) {
      controller.forEachExtentAnimationTickedSince(animations, countNow);
    }
    controller.forEachStandaloneExtentStart((nid, startExtent) {
      final index = controller.visibleIndexOfNid(nid);
      if (index < 0 ||
          index >= stagedNids.length ||
          stagedNids[index] != nid ||
          (startExtent - stagedExtents[index]).abs() > _kExtentStartTolerance) {
        return;
      }
      countNow(index, controller.getCurrentExtentNid(nid));
    });
    final result = tops;
    if (result == null) {
      return null;
    }
    var top = 0.0;
    for (var i = 0; i < result.length; i++) {
      final extent = result[i];
      result[i] = top;
      top += extent;
    }
    return result;
  }

  /// Consumes a pending baseline (if any) by snapshotting post-mutation
  /// offsets and installing the FLIP slide. Safe to call when none is
  /// pending, returns null at once.
  ///
  /// The install places every row by the extents the controller holds,
  /// which for a row never measured is [TreeController.defaultExtent].
  /// The returned record carries what [_finishConsumedBaseline] needs to
  /// re-base those slides once this layout has measured the rows.
  ///
  /// Runs inside [performLayout]. [TreeController.animateSlideFromOffsets]
  /// is safe to call here because the slide is driven by a raw [Ticker]:
  /// `Ticker.start()` does not fire listeners synchronously, so the first
  /// tick, and with it the listener chain that reaches `markNeedsLayout`
  /// / `markNeedsPaint` on this sliver, lands on the next vsync, outside
  /// layout.
  _ConsumeFinish<TKey>? _consumeSlideBaselineIfAny({
    required ViewportSnapshot currentViewport,
  }) {
    final pending = _composer.baselineSlot.consume();
    if (pending == null) return null;
    final baseline = pending.offsets;
    final duration = pending.duration;
    final curve = pending.curve;
    final consumeSnapshot = _snapshotVisibleOffsetsWithExtent(
      fillStructuralScratch: true,
    );
    final current = consumeSnapshot.offsets;
    // Read before anything below edits the baseline: its first
    // `stagedExtents.length` keys are the rows visible at the stage, in
    // visible order, until a key is removed. A freed key adds 0 first,
    // whatever it showed at the stage.
    var preTotal = 0.0;
    {
      final stagedExtents = pending.stagedExtents;
      final stagedMeasured = pending.stagedMeasured;
      var i = 0;
      for (final key in baseline.keys) {
        if (i >= stagedExtents.length) {
          break;
        }
        final nid = controller.nidOf(key);
        if (nid >= 0) {
          // A row shown at its measured extent counts at that extent: this
          // host's rows stand where it put them, though another host on
          // the same controller may have measured the row anew since.
          final atStage =
              controller.visibleIndexOfNid(nid) < 0 ||
              (stagedMeasured[i] != 0 && !controller.isAnimatingNid(nid));
          preTotal += atStage
              ? stagedExtents[i]
              : controller.getCurrentExtentNid(nid);
        }
        i++;
      }
    }
    final joined = <({int nid, double extent})>[];

    // CRITICAL: do NOT clear _phantomClipAnchors or _phantomExitGhosts
    // unconditionally. Both can hold entries whose slides are still in
    // flight from a prior consume cycle.
    //
    // Clearing _phantomExitGhosts would drop ghosts that an unrelated
    // moveNode happened to coincide with, so the ghost row pops out of
    // existence.
    //
    // Clearing _phantomClipAnchors mid-slide would remove the
    // direction-aware clip that was occluding part of an entry-phantom
    // row, so the previously-occluded portion suddenly appears (visual
    // pop on re-move).
    //
    // Instead, lazy-prune entries whose slides have settled
    // (both slide deltas at 0). New phantom processing
    // below will overwrite any entry whose key is touched this cycle.
    //
    // Exit ghosts carry their clip inside their consolidated [_ExitGhost]
    // record, whose lifecycle Step 0a owns under the dual settle
    // criterion ([_exitGhostIsLive]), so the own-slide criterion below
    // never sees a ghost still being absorbed. A ghost Step 0a
    // re-promoted in this layout is kept: its clip moved here, and an
    // ADJACENT ghost has no slide of its own until this consume composes
    // one. So is a row whose anchor holds a [_droppedAnchors] record: it
    // hides behind the dropped parent's painted part, which shrinks
    // whether or not the row itself slides.
    final migrated = _clipAnchorsMigratedThisLayout;
    final dropped = _droppedAnchors;
    _phantomClipAnchors?.removeWhere((key, anchor) {
      final nid = _controller.nidOf(key);
      if (nid < 0) return true; // key gone entirely
      if (migrated != null && migrated.contains(key)) {
        return false;
      }
      if (dropped != null && dropped.containsKey(anchor)) {
        return false;
      }
      return _controller.getSlideDeltaNid(nid) == 0.0 &&
          _controller.getSlideDeltaXNid(nid) == 0.0;
    });
    if (_phantomClipAnchors?.isEmpty ?? false) _phantomClipAnchors = null;

    // Mirror the lazy-prune for edge ghosts: remove entries whose slide
    // has settled or whose key has been freed.
    _composer.ghosts.pruneSettled();

    // The stage placed each row of `bases` from a base plus its slide;
    // each is rebuilt here from those parts on this layout's terms. A base
    // on a live viewport edge is fixed on screen, not to the content, so
    // it is that edge of currentViewport. A slide the ticker alone has
    // moved since the stage counts at its value now, and so does a held
    // make-room offset no instant change has touched since, a row's that
    // the stage held none for included, so a frame that ticked between the
    // stage and this consume moves no row the batch leaves where it is;
    // any other slide, one the mutation cancelled included, and any offset
    // a snap or a clear has set since, as a drop's does, counts as the
    // stage saw it. An extent animation is counted the same way: the structural
    // tops the stage summed are summed again with each row whose extent only
    // the ticker has moved since the stage at its extent now
    // (_stagedTopsAfterTicks), one a standalone animation a later call
    // installed from its staged extent included, and every row the stage placed
    // at its structural top takes its new one, a position the caller fixed
    // excepted. An exit record's base is not moved: both snapshots read it from
    // its anchor's last layout. After this, the baseline is in this layout's
    // frame, and every viewport question below asks currentViewport.
    final bases = pending.bases;
    final tops = _stagedTopsAfterTicks(
      pending.stagedExtents,
      pending.stagedNids,
      pending.extentAnimations,
    );
    if (tops != null) {
      final fixed = pending.fixed;
      var order = 0;
      baseline.updateAll((key, value) {
        final index = order++;
        if (index >= tops.length ||
            (bases?.containsKey(key) ?? false) ||
            (fixed?.contains(key) ?? false)) {
          return value;
        }
        final top = tops[index];
        return top == value.y ? value : (y: top, x: value.x);
      });
    }
    if (bases != null) {
      Set<int>? advanced;
      final slides = pending.slides;
      if (slides != null) {
        controller.forEachFlipSlideAdvancedSince(slides, (nid) {
          (advanced ??= <int>{}).add(nid);
        });
      }
      for (final MapEntry(key: key, value: base) in bases.entries) {
        if (!baseline.containsKey(key)) {
          continue;
        }
        final edge = base.edge;
        final baseY = edge != null
            ? currentViewport.baseForEdge(edge)
            : tops != null && base.order >= 0
            ? tops[base.order]
            : base.y;
        var slideY = base.slideY;
        var slideX = base.slideX;
        final nid = controller.nidOf(key);
        if (nid >= 0) {
          final flipAdvanced = advanced?.contains(nid) ?? false;
          final heldY = controller.heldPreviewBrokenSince(pending.previews, nid)
              ? base.heldY
              : controller.getHeldPreviewDeltaNid(nid);
          if (flipAdvanced || heldY != base.heldY) {
            final delta =
                (flipAdvanced
                    ? controller.getFlipSlideDeltaNid(nid)
                    : base.flipY) +
                heldY;
            slideY = base.exitRecord
                ? delta
                : _paintedSlideFrom(nid: nid, base: baseY, delta: delta);
          }
          if (flipAdvanced) {
            slideX = controller.getSlideDeltaXNid(nid);
          }
        }
        baseline[key] = (y: baseY + slideY, x: base.x + slideX);
      }
    }
    // A row the stage placed at its structural top with no slide held no
    // make-room offset then; one it holds now that no instant change has
    // touched since moved on from zero, so it counts too.
    final fixed = pending.fixed;
    for (final nid in controller.heldPreviewNids) {
      final key = controller.keyOfNid(nid);
      if (key == null ||
          (bases?.containsKey(key) ?? false) ||
          (fixed?.contains(key) ?? false) ||
          controller.heldPreviewBrokenSince(pending.previews, nid)) {
        continue;
      }
      final value = baseline[key];
      final heldY = controller.getHeldPreviewDeltaNid(nid);
      if (value == null || heldY == 0.0) {
        continue;
      }
      baseline[key] = (
        y: value.y + _paintedSlideFrom(nid: nid, base: value.y, delta: heldY),
        x: value.x,
      );
    }

    // Augment baseline with phantom priors for keys that were hidden at
    // moveNode time but became visible after mutation. The controller
    // staged a key-to-anchor relationship for each such key during
    // moveNode(animate: true); resolve each to the anchor's staged
    // position when that position is on screen, or else to the viewport
    // edge nearest it, where nothing paints.
    final relationships = controller.takePendingPhantomAnchors();
    if (relationships != null && relationships.isNotEmpty) {
      for (final entry in relationships.entries) {
        final key = entry.key;
        final anchorKey = entry.value;
        // Skip if baseline already has a real prior: the row was
        // visible at staging time and doesn't need a phantom.
        if (baseline.containsKey(key)) continue;
        // Skip if the row didn't actually become visible (e.g. moved
        // into another collapsed parent). No slide to install.
        if (!current.containsKey(key)) continue;
        final anchorPos = baseline[anchorKey];
        if (anchorPos == null) continue;
        final anchorExtent = _currentExtentOfKey(anchorKey);
        final anchorOnScreen = currentViewport.intersects(
          y: anchorPos.y,
          extent: anchorExtent,
        );
        // Add the ghost row's own in-flight slideDelta to the injected
        // baseline so engine composition gives the right painted-at-t=0
        // when the row already had a slide entry (rare composition case).
        // For the typical first-install case, ghostSlide* is 0 and the
        // formula reduces to the plain structural base.
        final ghostNid = controller.nidOf(key);
        final ghostSlideY = ghostNid >= 0
            ? controller.getSlideDeltaNid(ghostNid)
            : 0.0;
        final ghostSlideX = ghostNid >= 0
            ? controller.getSlideDeltaXNid(ghostNid)
            : 0.0;
        if (anchorOnScreen) {
          // Anchor visible: phantom prior = anchor's painted position
          // (anchorPos already includes anchor's slideDelta via the
          // staging snapshot) plus the ghost row's own slideDelta.
          // Clip during paint so the anchor occludes the emerging row's
          // overlap.
          baseline[key] = (
            y: anchorPos.y + ghostSlideY,
            x: anchorPos.x + ghostSlideX,
          );
          (_phantomClipAnchors ??= <TKey, TKey>{})[key] = anchorKey;
          // A dropped parent keeps to the box it stood in, the one its
          // revealed rows hide behind (_droppedAnchorDelta).
          if (controller.isPendingDeletion(anchorKey)) {
            (_droppedAnchors ??= <TKey, ({double top, double extent})>{})
                .putIfAbsent(anchorKey, () {
                  return (top: anchorPos.y, extent: anchorExtent);
                });
          }
          if (ghostNid >= 0) {
            joined.add((
              nid: ghostNid,
              extent: controller.getCurrentExtentNid(ghostNid),
            ));
          }
        } else {
          // Anchor off screen: start at the viewport edge nearest it. No
          // clip, the row enters from a region nothing paints into.
          final edge = currentViewport.edgeFor(anchorPos.y);
          final edgeY = currentViewport.baseForEdge(edge);
          baseline[key] = (
            y: edgeY + ghostSlideY,
            x: anchorPos.x + ghostSlideX,
          );
          if (ghostNid >= 0) {
            joined.add((
              nid: ghostNid,
              extent: controller.getCurrentExtentNid(ghostNid),
            ));
          }
        }
      }
    }

    // The visible rows the baseline holds no prior for even after the
    // phantom augmentation: rows a mutation made visible after the stage.
    // The finish starts each below its predecessor's painted part.
    final unbaselined = <({TKey key, int nid, int index})>[];
    {
      final visible = controller.visibleNodes;
      final orderNids = controller.orderNidsView;
      for (int i = 0; i < visible.length; i++) {
        final key = visible[i];
        if (!baseline.containsKey(key)) {
          final nid = orderNids[i];
          unbaselined.add((key: key, nid: nid, index: i));
          joined.add((nid: nid, extent: controller.getCurrentExtentNid(nid)));
        }
      }
    }

    // Each anchor-clipped exit record this consume makes, with the tuck
    // its destination subtracted: both read estimated extents, which this
    // layout's measurement can change.
    List<({TKey key, double tuck})>? clippedExits;

    // Symmetric exit-phantom handling: keys that were visible at staging
    // time but are now hidden. Inject the exit anchor's painted position
    // as the slide DESTINATION (current[key] = anchor.position), retain
    // the ghost render box past visible-order purge, and paint the ghost
    // in a separate pass clipped so it visually disappears into the
    // anchor's row.
    // Resolve the exit-anchor slide DESTINATION against the
    // SETTLED snapshot (full-extent prefix-sum) rather than the
    // current/animated snapshot. When the source section empties to an
    // *entering* placeholder (extent 0 to full), the current-extent prefix-sum
    // under-counts the anchor's y and the exit slide degenerates to ~0; the
    // settled snapshot gives the anchor's post-settle y so the row slides the
    // full FLIP distance. Computed once and shared by the controller-staged
    // exit-phantom block below and the render-side vanish fallback. Only the
    // on-screen-anchor branches consult it; off-screen branches still slide
    // toward the live viewport edge (settled vs current extent does not change
    // which viewport edge an off-screen anchor maps to).
    final settled = snapshotSettledVisibleOffsets();
    final exitRels = controller.takePendingExitPhantomAnchors();
    if (exitRels != null && exitRels.isNotEmpty) {
      for (final entry in exitRels.entries) {
        final key = entry.key;
        final anchorKey = entry.value;
        // Skip if the row IS in current: it became visible somehow,
        // not actually exiting. Standard slide path applies.
        if (current.containsKey(key)) continue;
        // Skip if baseline doesn't have the row, it wasn't actually
        // visible at staging time. Can't slide a row with no prior.
        if (!baseline.containsKey(key)) continue;
        // Anchor must be in current (it's the new visible parent, must
        // be in visibleNodes post-mutation).
        final anchorCurrent = current[anchorKey];
        if (anchorCurrent == null) continue;
        // Add the ghost row's own in-flight slideDelta, see entry-phantom
        // block above for the rationale.
        final ghostNid = controller.nidOf(key);
        final ghostSlideY = ghostNid >= 0
            ? controller.getSlideDeltaNid(ghostNid)
            : 0.0;
        final ghostSlideX = ghostNid >= 0
            ? controller.getSlideDeltaXNid(ghostNid)
            : 0.0;
        // Inject destination = anchor's SETTLED painted position + ghost
        // row's own slideDelta. The settled y is where the anchor lands
        // once in-flight extent animations (e.g. an entering placeholder
        // above it) complete, the correct FLIP "after", PLUS the
        // anchor's HELD make-room preview offset, which never decays and
        // is therefore part of the resting position rather than
        // something the FLIP will unwind (`_reorder_preview_engine.dart`).
        // That held term is what makes this destination agree with the
        // Pass A.5 base ([_exitGhostPaintedBaseScrollSpace]); omitting
        // it at either one of the two sites snaps the ghost by exactly
        // the preview offset at t=0. Fall back to the
        // current/animated y if the anchor is somehow absent from the
        // settled walk (defensive; should not happen for a visible anchor).
        // Indent (x) is already settled in `anchorCurrent`, so keep it.
        //
        // NO STICKY READ (load-bearing): this consume-time destination
        // MUST NOT read `_sticky.infoForNid` / `pinnedY`. The sticky set
        // is recomputed by `computeStickyHeaders` later in this same
        // `performLayout`, after this consume runs, so `_sticky` is
        // STALE here (prior frame's
        // value, or null
        // on the FIRST reparent frame, exactly when the destination set
        // just changed). Injecting a pinned y here would either corrupt
        // the slide DISTANCE or read garbage. The sticky-pinned
        // convergence is applied at PAINT time via
        // `_anchorPaintedBounds` (Pass A.5 ghost paint + EXIT clip +
        // Pass A.7), never here.
        //
        // The rule is about LAYOUT-DEPENDENT reads, not about the value
        // being purely structural.
        // [TreeController.getHeldPreviewDeltaNid] is a dense per-nid read
        // with no layout dependency and no `_sticky` involvement, so
        // adding it here is INSIDE the rule, not an exception to it.
        final anchorNidForDest = controller.nidOf(anchorKey);
        final settledAnchorY =
            (settled[anchorKey]?.y ?? anchorCurrent.y) +
            controller.getHeldPreviewDeltaNid(anchorNidForDest);
        // The record converges on that destination only when it is on
        // screen, judged in currentViewport by the clamp's predicate on
        // where a row comes to rest. An anchor painted on screen while it
        // slides out to rest off screen gets an edge record, and so does
        // one with less than a pixel showing, which the clamp sends out
        // as an edge ghost.
        final anchorOnScreen = currentViewport.meaningfullyVisible(
          y: settledAnchorY,
          extent: _currentExtentOfKey(anchorKey),
        );
        if (anchorOnScreen) {
          // Direction-aware tuck. The card
          // slides toward a SMALLER y (from below) implies UPWARD / body-side
          // approach implies a card TALLER than the collapsed destination
          // header
          // gets an extra `tuck` so its BOTTOM reaches the band BOTTOM (no
          // last-frame pop). `baseline[key]` is non-null here: the loop
          // `continue`s above if `!baseline.containsKey(key)`. The same
          // `_exitTuckFor` magnitude is subtracted at the Pass A.5 paint
          // anchor so the two convergence sites cannot diverge (no t=0
          // jump). DOWNWARD / equal-height implies tuck 0, so distance
          // unchanged.
          final slidUp = settledAnchorY < baseline[key]!.y;
          final tuck = _exitTuckFor(
            ghostNid: ghostNid,
            anchorKey: anchorKey,
            slidUp: slidUp,
          );
          current[key] = (
            y: settledAnchorY - tuck + ghostSlideY,
            x: anchorCurrent.x + ghostSlideX,
          );
          (clippedExits ??= <({TKey key, double tuck})>[]).add((
            key: key,
            tuck: tuck,
          ));
          // Single consolidated record: anchor + persisted direction
          // decision (so the paint pass, which has no baseline,
          // reproduces it exactly) + the direction-aware EXIT clip flag
          // so the anchor occludes the ghost as it slides in.
          (_phantomExitGhosts ??=
              <TKey, _ExitGhost<TKey>>{})[key] = _ExitGhost<TKey>(
            anchor: anchorKey,
            slidUp: slidUp,
            clipped: true,
          );
        } else {
          // Anchor rests off-screen: ghost slides toward the current
          // viewport edge (with overhang) nearest the anchor's settled
          // position. No clip, the ghost simply slides
          // off-screen and disappears. The consume-time EDGE enum is
          // persisted (single-writer) so Pass A.5 paints the ghost from
          // the LIVE edge, whether or not the off-screen anchor is
          // mounted.
          final edge = currentViewport.edgeFor(settledAnchorY);
          final edgeY = currentViewport.baseForEdge(edge);
          current[key] = (
            y: edgeY + ghostSlideY,
            x: controller.getIndent(anchorKey) + ghostSlideX,
          );
          (_phantomExitGhosts ??= <TKey, _ExitGhost<TKey>>{})[key] =
              _ExitGhost<TKey>(anchor: anchorKey, edge: edge);
        }
      }
    }

    // Render-side fallback for vanishing keys: any baseline key NOT in
    // current AND not handled by the controller-staged exit phantom
    // above. The most common case is a ghost re-moved to ANOTHER
    // collapsed parent, the controller's exit-phantom check requires
    // wasVisible=true (in _order) at moveNode time, but a ghost is
    // hidden, so the controller doesn't stage. Without this fallback
    // the row gets no slide and pops out of existence on the next
    // ghost-paint pass when its old (now-stale) ghost relationship is
    // pruned by the slide-settled check.
    //
    // Walk the controller's CURRENT parent chain to find the deepest
    // visible new ancestor, same anchor logic as the controller's
    // exit-phantom block, just derived render-side because we have
    // access to controller.getParent and isVisible.
    for (final key in baseline.keys.toList()) {
      if (current.containsKey(key)) continue;
      // Already handled by controller-staged exit phantom above? Skip.
      if (_phantomExitGhosts != null && _phantomExitGhosts!.containsKey(key)) {
        continue;
      }
      TKey? cursor = controller.getParent(key);
      while (cursor != null && !controller.isVisible(cursor)) {
        cursor = controller.getParent(cursor);
      }
      if (cursor == null) continue;
      final anchorCurrent = current[cursor];
      if (anchorCurrent == null) continue;
      // Add the ghost row's own in-flight slideDelta, same rationale as
      // controller-staged exit-phantom block above.
      final ghostNid = controller.nidOf(key);
      final ghostSlideY = ghostNid >= 0
          ? controller.getSlideDeltaNid(ghostNid)
          : 0.0;
      final ghostSlideX = ghostNid >= 0
          ? controller.getSlideDeltaXNid(ghostNid)
          : 0.0;
      // Render-side fallback half: same settled-destination substitution
      // as the controller-staged exit-phantom block above, slide toward
      // the anchor's settled y, structural plus its HELD preview offset,
      // not its current/animated y.
      //
      // NO STICKY READ (same contract as the controller-staged branch
      // above): do NOT read `_sticky` here, it is stale at consume time
      // (before `computeStickyHeaders`). Sticky-pinned convergence is a
      // PAINT-time re-base via `_anchorPaintedBounds`.
      final cursorNidForDest = controller.nidOf(cursor);
      final settledCursorY =
          (settled[cursor]?.y ?? anchorCurrent.y) +
          controller.getHeldPreviewDeltaNid(cursorNidForDest);
      // Clipped or edge by where the anchor rests, as the
      // controller-staged branch above decides.
      final anchorOnScreen = currentViewport.meaningfullyVisible(
        y: settledCursorY,
        extent: _currentExtentOfKey(cursor),
      );
      if (anchorOnScreen) {
        // Direction-aware tuck: same shared helper, same
        // consume/paint-must-agree discipline as the controller-staged
        // branch above, here using `cursor` (the deepest visible new
        // ancestor) as the anchor.
        // `baseline[key]` is guaranteed present: the loop walks
        // `baseline.keys`.
        final slidUp = settledCursorY < baseline[key]!.y;
        final tuck = _exitTuckFor(
          ghostNid: ghostNid,
          anchorKey: cursor,
          slidUp: slidUp,
        );
        current[key] = (
          y: settledCursorY - tuck + ghostSlideY,
          x: anchorCurrent.x + ghostSlideX,
        );
        (clippedExits ??= <({TKey key, double tuck})>[]).add((
          key: key,
          tuck: tuck,
        ));
        (_phantomExitGhosts ??= <TKey, _ExitGhost<TKey>>{})[key] =
            _ExitGhost<TKey>(anchor: cursor, slidUp: slidUp, clipped: true);
      } else {
        final edge = currentViewport.edgeFor(settledCursorY);
        final edgeY = currentViewport.baseForEdge(edge);
        current[key] = (
          y: edgeY + ghostSlideY,
          x: controller.getIndent(cursor) + ghostSlideX,
        );
        // Consume-time edge persisted (single-writer) for the Pass A.5
        // EDGE-FALLBACK: same rationale as the controller-staged branch.
        (_phantomExitGhosts ??= <TKey, _ExitGhost<TKey>>{})[key] =
            _ExitGhost<TKey>(anchor: cursor, edge: edge);
      }
    }

    // Ghosts that became visible again are pruned by Step 0a
    // (_pruneSettledPhantomExitGhosts) at the start of EVERY layout,
    // including this one, which ran before this consume, so no
    // re-visible entries can exist here: this cycle's injection loop
    // above only adds entries for keys that are hidden post-mutation.
    // Step 0a is the single owner: pruning here as well would leave
    // non-staging mutations (which never consume) painting re-promoted
    // ghosts twice.

    // Step 3b: a row that was an edge ghost in the previous cycle has
    // now become an exit-phantom (anchor-based) ghost via the phantom
    // injection above (mutation moved it under a hidden parent).
    // Drop the edge-ghost entry: the exit-phantom mechanism takes over
    // paint and composition. No preserve-flag clear needed (set-only
    // semantics; engine resets via composition path).
    final exitGhostKeys = _phantomExitGhosts?.keys;
    if (exitGhostKeys != null) {
      _composer.ghosts.dropForKeysThatBecameAnchorGhosts(exitGhostKeys);
    }

    // Steps 4-6: re-evaluate active edge ghosts (re-promote / direction
    // flip / stays-same), apply slide-IN clamp + new ghost installs for
    // non-ghost keys, then remove ghost-stays-same-edge from the batch
    // so the engine doesn't re-baseline them.
    final ghostKeysTouchedThisCycle = <TKey>{};
    final candidates = <ClampCandidate<TKey>>[];
    _composer.ghosts.reEvaluateGhostStatus(
      baseline: baseline,
      current: current,
      viewport: currentViewport,
      duration: duration,
      curve: curve,
      ghostKeysTouchedThisCycle: ghostKeysTouchedThisCycle,
      structuralTopAt: (index) {
        return _consumeStructuralScratch[index];
      },
    );
    _composer.ghosts.applyClampAndInstallNewGhosts(
      baseline: baseline,
      current: current,
      viewport: currentViewport,
      duration: duration,
      curve: curve,
      ghostKeysTouchedThisCycle: ghostKeysTouchedThisCycle,
      hasExitRecord: (key) {
        return _phantomExitGhosts?.containsKey(key) ?? false;
      },
      candidatesOut: candidates,
    );
    _composer.ghosts.limitStaysToSideways(
      baseline: baseline,
      current: current,
      ghostKeysTouchedThisCycle: ghostKeysTouchedThisCycle,
    );

    // Snapshot the keys that the engine batch is about to touch, we
    // need this for Step 8 below (mark all of them with preserve so
    // subsequent batches don't restart their progress clocks).
    final batchedKeys = <TKey>[];
    for (final key in baseline.keys) {
      if (current.containsKey(key)) batchedKeys.add(key);
    }

    // Step 7: hand to engine. No maxSlideDistance, the render-side
    // clamp/ghost mechanism already bounds each row's delta to
    // viewport + overhang. Direct callers of
    // controller.animateSlideFromOffsets may still pass one explicitly.
    controller.animateSlideFromOffsets(
      baseline,
      current,
      duration: duration,
      curve: curve,
    );

    // Step 7b: re-prune the edge-ghost registry after the engine call.
    //
    // The engine's composition path (`_slide_animation_engine.dart`,
    // composition branch with `composedY == 0.0 && composedX == 0.0`)
    // CLEARS the slide entry without notifying the render layer. If
    // this row was kept in the ghost registry by `reEvaluateGhostStatus`'s
    // direction-flip branch (or by stays-same), the entry survives the
    // engine clear. The next paint then takes a broken path:
    //
    //   * Standard pass A skips the row because
    //     the ghost registry has an entry for `nodeId`.
    //   * Edge-ghost paint pass A.6 sees `getSlideDeltaNid == 0` and
    //     prunes the entry instead of painting (lazy-prune of settled
    //     ghosts).
    //
    // Net effect: the row is invisible for one paint while its
    // structural slot in the viewport sits empty. The user sees a gap
    // that only resolves on the NEXT layout (e.g. a scroll), where the
    // map no longer has the entry and standard paint runs normally.
    //
    // The repeated prune here drops any entry the engine just cleared,
    // so standard paint A can render the row at its (already-up-to-date
    // by Pass 2 measurement) `parentData.layoutOffset`.
    _composer.ghosts.pruneSettled();

    // Step 8: mark preserve-progress flag for EVERY slide installed/
    // composed by this consume, edge ghosts, anchor-based exit ghosts,
    // AND every other slide in the batch. Without this, subsequent
    // batches (rapid mutations / autoscroll) would re-baseline these
    // un-touched-next-time slides, restarting their progress clock and
    // making them effectively never settle. The user-visible symptom
    // was rows stuck mid-slide, appearing as "gaps" / "wrong widget at
    // position" / "snap to final at settle" in the example app's
    // `Reparent ALL` repeated-tap scenario.
    //
    // Set-only semantics: engine clears the flag implicitly when the
    // slide entry is destroyed (settles, cancelled, or replaced via
    // composition).
    for (final key in batchedKeys) {
      controller.markSlidePreserveProgress(key);
    }
    _syncPreserveProgressFlags();

    // Step 9: clean up if engine has no slides remaining (Duration.zero
    // short-circuit, all installs were no-ops, etc.).
    //
    // FLIP-only gate, not the composed `hasActiveSlides`: a held make-room
    // preview keeps the composed flag true for an entire drag, and ghosts
    // are FLIP artifacts. See `GhostRegistry.pruneSettled`.
    if (!controller.hasActiveFlipSlides) {
      _composer.ghosts.clearAll();
    }
    return (
      duration: duration,
      curve: curve,
      preTotal: preTotal,
      consumeTotal: consumeSnapshot.structuralExtent,
      viewport: currentViewport,
      candidates: candidates,
      settled: settled,
      clippedExits: clippedExits,
      unbaselined: unbaselined,
      joined: joined,
    );
  }

  /// Re-bases the slides the consume behind [finish] installed onto the
  /// positions this layout's measurements gave the rows, so that each row
  /// is painted at its baseline at t = 0 whatever height a row placed by
  /// [TreeController.defaultExtent] turned out to have. Runs once per
  /// consume, after every measurement of the layout and before its scroll
  /// correction.
  ///
  /// [firstMovedIndex] is the first visible index whose structural top
  /// the measurements may have moved, the visible count when none moved;
  /// rows before it keep the tops the consume's snapshot gave them.
  /// [correctedAboveAnchor] is the layout's `aboveAnchorDelta` when it
  /// emits a scroll correction, 0 otherwise: the correction moves `pixels`
  /// with the content, so that share of a shift moves no row on screen.
  ///
  /// - Each clamp candidate whose structural top moved by more than 0.01
  ///   is classified again by [GhostRegistry.classifyClamp] at its new
  ///   target and measured extent, and its start delta follows the class;
  ///   an edge-ghost entry it no longer earns is removed, and one it now
  ///   earns is installed.
  /// - Each anchor-clipped exit record keeps the painted top its slide
  ///   starts from when its anchor's settled top or its tuck changed.
  /// - Each row the baseline lacked starts below its predecessor's painted
  ///   part, classified by the same rule.
  ///
  /// The deltas go to the engine in one
  /// [TreeControllerInternals.rebaseSlidesNid] call on the consume's spec,
  /// and each is marked to preserve its progress, as the consume marks its
  /// batch.
  ///
  /// Then the change of the rows' total since the stage becomes an
  /// extent-debt term of this host on the consume's spec
  /// ([TreeControllerInternals.installExtentDebt]), so the reported extent
  /// eases from the total shown before the batch, as the rows slide from
  /// where they stood. The term holds the rows the batch joined and left,
  /// each joined row's change of extent in this layout's measurement
  /// included unless the row lay above `scrollOffset`, where the scroll
  /// correction absorbs it, and each change in [remeasured], which this
  /// layout's measurement made to a row both snapshots hold whose stored
  /// extent was already a measurement, such as a moved row its batch
  /// gives a new height, and, through `preTotal`, each such change another
  /// host on the controller measured since the stage. A first measurement
  /// of a row both snapshots hold corrects an estimate nothing painted, and
  /// changes the extent at once.
  void _finishConsumedBaseline(
    _ConsumeFinish<TKey> finish, {
    required int firstMovedIndex,
    required double correctedAboveAnchor,
    required List<_Remeasured> remeasured,
  }) {
    final visibleCount = controller.visibleNodeCount;
    final scratch = _consumeStructuralScratch;
    final scrollOffset = constraints.scrollOffset;
    final viewport = finish.viewport;
    final startDeltas = <int, double>{};
    final startKeys = <TKey>[];
    var registryChanged = false;

    double structuralTopAt(int index, int nid) {
      return index < firstMovedIndex
          ? scratch[index]
          : _structuralOffsetAt(index, nid);
    }

    double startDeltaFor({
      required TKey key,
      required int nid,
      required ({ClampClass cls, double startY, ViewportEdge? edge}) clamp,
      required double target,
    }) {
      final result = _startDeltaForClamp(
        key: key,
        nid: nid,
        clamp: clamp,
        target: target,
        viewport: viewport,
        duration: finish.duration,
        curve: finish.curve,
      );
      registryChanged = registryChanged || result.registryChanged;
      return result.delta;
    }

    if (firstMovedIndex < visibleCount) {
      for (final candidate in finish.candidates) {
        final nid = candidate.nid;
        if (nid < 0) continue;
        final index = controller.visibleIndexOfNid(nid);
        // Exit ghosts have no visible index; their records follow below.
        if (index < firstMovedIndex) continue;
        var shift = _structuralOffsetAt(index, nid) - scratch[index];
        final bottomBeforeMeasurement = index + 1 < visibleCount
            ? scratch[index + 1]
            : finish.consumeTotal;
        if (bottomBeforeMeasurement > scrollOffset) {
          shift -= correctedAboveAnchor;
        }
        if (shift.abs() <= 0.01) continue;
        final target = candidate.target + shift;
        final clamp = GhostRegistry.classifyClamp(
          prior: candidate.prior,
          target: target,
          extent: controller.getCurrentExtentNid(nid),
          inFlight: candidate.inFlight,
          viewport: viewport,
        );
        startDeltas[nid] = startDeltaFor(
          key: candidate.key,
          nid: nid,
          clamp: clamp,
          target: target,
        );
        startKeys.add(candidate.key);
      }
    }

    final exits = finish.clippedExits;
    final records = _phantomExitGhosts;
    if (exits != null && records != null) {
      final settledAfter = _settledTopsOfAnchors(exits, records);
      for (final exit in exits) {
        final record = records[exit.key];
        if (record == null || !record.clipped) continue;
        final ghostNid = controller.nidOf(exit.key);
        final anchorNid = controller.nidOf(record.anchor);
        final before = finish.settled[record.anchor]?.y;
        final after = settledAfter[anchorNid];
        if (ghostNid < 0 || before == null || after == null) continue;
        final tuck = _exitTuckFor(
          ghostNid: ghostNid,
          anchorKey: record.anchor,
          slidUp: record.slidUp,
        );
        final shift = (after - before) - (tuck - exit.tuck);
        if (shift.abs() <= 0.01) continue;
        startDeltas[ghostNid] = controller.getFlipSlideDeltaNid(ghostNid) - shift;
        startKeys.add(exit.key);
      }
    }

    final unbaselined = finish.unbaselined;
    if (unbaselined.isNotEmpty) {
      final visible = controller.visibleNodes;
      final orderNids = controller.orderNidsView;
      final ghostViewport = _composer.hasGhosts ? viewport : null;
      var lastIndex = -1;
      var lastTop = 0.0;
      for (final row in unbaselined) {
        final index = row.index;
        var prior = 0.0;
        if (index > 0) {
          final previousNid = orderNids[index - 1];
          final previousTop = lastIndex == index - 1
              ? lastTop
              : _paintedTopOf(
                  nid: previousNid,
                  key: visible[index - 1],
                  structuralTop: structuralTopAt(index - 1, previousNid),
                  ghostViewport: ghostViewport,
                  flipDelta: startDeltas[previousNid],
                );
          prior = previousTop + controller.getCurrentExtentNid(previousNid);
        }
        final target = structuralTopAt(index, row.nid);
        final clamp = GhostRegistry.classifyClamp(
          prior: prior,
          target: target,
          extent: controller.getCurrentExtentNid(row.nid),
          inFlight:
              controller.getFlipSlideDeltaNid(row.nid) != 0.0 ||
              controller.getSlideDeltaXNid(row.nid) != 0.0,
          viewport: viewport,
        );
        startDeltas[row.nid] = startDeltaFor(
          key: row.key,
          nid: row.nid,
          clamp: clamp,
          target: target,
        );
        startKeys.add(row.key);
        lastIndex = index;
        lastTop = clamp.cls == ClampClass.drop ? target : clamp.startY;
      }
    }

    if (startDeltas.isNotEmpty) {
      controller.rebaseSlidesNid(
        startDeltas,
        duration: finish.duration,
        curve: finish.curve,
      );
      for (final key in startKeys) {
        controller.markSlidePreserveProgress(key);
      }
      _pruneGhostsAfterRebase();
    }
    if (registryChanged) {
      _syncPreserveProgressFlags();
    }

    var measuredChange = 0.0;
    for (final row in finish.joined) {
      final index = controller.visibleIndexOfNid(row.nid);
      if (index < 0) continue;
      if (scratch[index] + row.extent <= scrollOffset) continue;
      measuredChange += controller.getCurrentExtentNid(row.nid) - row.extent;
    }
    if (remeasured.isNotEmpty) {
      // A joined row's change is counted above, by the joined rows' rule.
      final joinedNids = <int>{for (final row in finish.joined) row.nid};
      for (final row in remeasured) {
        if (!joinedNids.contains(row.nid)) {
          measuredChange += row.change;
        }
      }
    }
    controller.installExtentDebt(
      this,
      finish.preTotal - finish.consumeTotal - measuredChange,
      duration: finish.duration,
      curve: finish.curve,
    );

    // A record the consume's slides left without motion, as every one is
    // when the reorderSlide family is off, would keep its row retained
    // (isNodeRetained), and the next staged mutation's snapshot would
    // carry it on. Reap it by the lifecycle's one criterion, so this
    // layout's eviction drops the row.
    final ghostRecords = _phantomExitGhosts;
    if (ghostRecords != null) {
      ghostRecords.removeWhere((key, record) {
        final nid = controller.nidOf(key);
        return nid < 0 ||
            !_exitGhostIsLive(
              ghostNid: nid,
              anchorKey: record.anchor,
              ghostDeltaX: controller.getSlideDeltaXNid(nid),
            );
      });
      if (ghostRecords.isEmpty) {
        _phantomExitGhosts = null;
      }
    }
  }

  /// The FLIP start delta that paints the row [nid] with key [key], of the
  /// class [clamp] gives it, at `clamp.startY` (sliver scroll space) over
  /// its structural [target] in [viewport], keeping its edge-ghost entry
  /// in step with its class; an entry it installs runs on [duration] and
  /// [curve]. Also reports whether the registry changed.
  ({double delta, bool registryChanged}) _startDeltaForClamp({
    required TKey key,
    required int nid,
    required ({ClampClass cls, double startY, ViewportEdge? edge}) clamp,
    required double target,
    required ViewportSnapshot viewport,
    required Duration duration,
    required Curve curve,
  }) {
    var registryChanged = false;
    final held = controller.getHeldPreviewDeltaNid(nid);
    final edge = clamp.edge;
    if (clamp.cls == ClampClass.ghost && edge != null) {
      final edgeBase = viewport.baseForEdge(edge);
      if ((clamp.startY - edgeBase).abs() > 0.01) {
        if (_composer.ghosts.entryFor(key) == null) {
          _composer.ghosts.installEdgeGhost(
            key,
            edge: edge,
            duration: duration,
            curve: curve,
          );
          registryChanged = true;
        }
        return (
          delta: clamp.startY - edgeBase - held,
          registryChanged: registryChanged,
        );
      }
    }
    if (_composer.ghosts.entryFor(key) != null) {
      _composer.ghosts.removeEntry(key);
      registryChanged = true;
    }
    if (clamp.cls == ClampClass.drop) {
      return (delta: 0.0, registryChanged: registryChanged);
    }
    return (
      delta: clamp.startY - target - held,
      registryChanged: registryChanged,
    );
  }

  /// Re-aims, on the structural tops this layout measured, the slides of
  /// rows sliding to or from a viewport edge whose aim was decided on tops
  /// read before the measurement, which for a row never measured are
  /// estimates: each slide in [promoted], which this layout's scroll
  /// brought back on screen, whose measured top differs from its aim, and
  /// each edge ghost whose measured top is on screen in [viewport]. Each
  /// is classified by [GhostRegistry.classifyClamp] from the top it is
  /// painted at, and starts there, an edge-ghost entry following its
  /// class. Runs after every measurement of the layout; no scroll
  /// correction follows it, as none is allowed while an edge ghost or a
  /// FLIP slide runs.
  void _reaimEdgeSlidesOnMeasurement({
    required List<EdgeSlideAim<TKey>>? promoted,
    required ViewportSnapshot viewport,
  }) {
    List<({EdgeSlideAim<TKey> aim, double measured})>? rows;
    if (promoted != null) {
      for (final aim in promoted) {
        final index = controller.visibleIndexOfNid(aim.nid);
        if (index < 0) continue;
        final measured = _structuralOffsetAt(index, aim.nid);
        if ((measured - aim.target).abs() <= 0.01) continue;
        (rows ??= []).add((aim: aim, measured: measured));
      }
    }
    // Every entry left here paints as an edge ghost: the prunes before
    // this step reaped those whose slide has settled.
    for (final key in _composer.ghosts.activeKeys) {
      final nid = controller.nidOf(key);
      if (nid < 0) continue;
      final index = controller.visibleIndexOfNid(nid);
      if (index < 0) continue;
      final measured = _structuralOffsetAt(index, nid);
      if (!viewport.meaningfullyVisible(
        y: measured,
        extent: controller.getCurrentExtentNid(nid),
      )) {
        continue;
      }
      final entry = _composer.ghosts.entryFor(key)!;
      (rows ??= []).add((
        aim: (
          key: key,
          nid: nid,
          prior: _paintedTopOf(
            nid: nid,
            key: key,
            structuralTop: measured,
            ghostViewport: viewport,
          ),
          target: measured,
          duration: entry.duration,
          curve: entry.curve,
        ),
        measured: measured,
      ));
    }
    if (rows == null) {
      return;
    }
    var registryChanged = false;
    final groups = <(Duration, Curve), Map<int, double>>{};
    for (final row in rows) {
      final aim = row.aim;
      final clamp = GhostRegistry.classifyClamp(
        prior: aim.prior,
        target: row.measured,
        extent: controller.getCurrentExtentNid(aim.nid),
        inFlight: true,
        viewport: viewport,
      );
      final result = _startDeltaForClamp(
        key: aim.key,
        nid: aim.nid,
        clamp: clamp,
        target: row.measured,
        viewport: viewport,
        duration: aim.duration,
        curve: aim.curve,
      );
      registryChanged = registryChanged || result.registryChanged;
      groups.putIfAbsent((aim.duration, aim.curve), () {
        return <int, double>{};
      })[aim.nid] = result.delta;
    }
    for (final MapEntry(key: spec, value: deltas) in groups.entries) {
      controller.rebaseSlidesNid(deltas, duration: spec.$1, curve: spec.$2);
    }
    for (final row in rows) {
      controller.markSlidePreserveProgress(row.aim.key);
    }
    _pruneGhostsAfterRebase();
    if (registryChanged) {
      _syncPreserveProgressFlags();
    }
  }

  /// Drops the edge-ghost entries a re-base of start deltas left without a
  /// slide: a re-base can clear an entry a registry ghost composes against,
  /// as the consume's install can (its Step 7b and Step 9). FLIP-only, as
  /// `GhostRegistry.pruneSettled` is.
  void _pruneGhostsAfterRebase() {
    if (!_composer.hasGhosts) {
      return;
    }
    if (!controller.hasActiveFlipSlides) {
      _composer.ghosts.clearAll();
    } else {
      _composer.ghosts.pruneSettled();
    }
  }

  /// The lowest bottom, in sliver scroll space, of the painted part of
  /// each row a pass paints off its structural slot: each visible row with
  /// a FLIP entry and a box (an edge ghost at its live edge base), each
  /// exit record [_exitGhostIsLive] keeps, and the last visible row with
  /// no FLIP entry whose structural top lies above the paint region's end.
  /// A part is the slot `_paintRow` clips the row to, from its live edge
  /// base for an edge ghost, or the box Pass A.5 paints for an exit
  /// record, cut by its phantom clip and by the paint region;
  /// an empty part adds nothing. Sticky rows paint from their own pass,
  /// whose inflation the geometry adds, and add nothing here.
  ///
  /// The row set reads FLIP entries only: a held make-room offset moves
  /// rows only within the rows' total. 0.0, reading no row, when no FLIP
  /// entry, exit record or edge ghost exists.
  ///
  /// An exit ghost paints its full box, while the extent debt counts a
  /// left row at the extent it showed at the stage. So a row hidden
  /// mid-collapse into a collapsed parent above it raises the reported
  /// extent, in the layout that hides it, by what its collapse had left.
  ///
  /// Reads this layout's parentData and sticky set, so it runs after the
  /// parentData refresh and the sticky recompute. [viewport] is the
  /// snapshot [performLayout] builds for this layout, and the per-row
  /// rules are methods ([_raisedByVisibleRow], [_raisedByPart]) rather
  /// than local functions, so the pass, which runs on every layout of a
  /// slide, allocates no snapshot and no closure.
  double _lowestPaintedBottom(ViewportSnapshot viewport) {
    final records = _phantomExitGhosts;
    final hasRecords = records != null && records.isNotEmpty;
    final hasFlip = controller.hasActiveFlipSlides;
    if (!hasFlip && !hasRecords && !_composer.hasGhosts) {
      return 0.0;
    }
    final scrollOffset = constraints.scrollOffset;
    final remainingPaintExtent = constraints.remainingPaintExtent;
    final regionEnd = scrollOffset + remainingPaintExtent;
    var lowest = 0.0;

    if (hasFlip) {
      for (final nid in controller.activeFlipSlideNids) {
        _debugPaintedBottomVisits++;
        // An entry with no visible index paints only through its exit
        // record, read below; with none, no pass paints it.
        if (controller.visibleIndexOfNid(nid) < 0) {
          continue;
        }
        final key = controller.keyOfNid(nid);
        if (key != null) {
          lowest = _raisedByVisibleRow(
            lowest,
            nid: nid,
            key: key,
            viewport: viewport,
          );
        }
      }
    }

    if (hasRecords) {
      for (final entry in records.entries) {
        _debugPaintedBottomVisits++;
        final ghostKey = entry.key;
        final ghost = entry.value;
        final ghostNid = controller.nidOf(ghostKey);
        if (ghostNid < 0) {
          continue;
        }
        if (!_exitGhostIsLive(
          ghostNid: ghostNid,
          anchorKey: ghost.anchor,
          ghostDeltaX: controller.getSlideDeltaXNid(ghostNid),
        )) {
          continue;
        }
        final child = _children[ghostKey];
        if (child == null) {
          continue;
        }
        final base = _exitGhostPaintedBaseScrollSpace(
          ghostKey: ghostKey,
          ghost: ghost,
          viewport: viewport,
        );
        if (base == null) {
          continue;
        }
        final top = base.y + controller.getSlideDeltaNid(ghostNid);
        // Pass A.5 clips only a ghost whose anchor has a box.
        final clip = _children[ghost.anchor] == null
            ? null
            : _resolvePhantomAnchorBounds(
                nid: ghostNid,
                paintedY: top - scrollOffset,
                offset: Offset.zero,
                remainingPaintExtent: remainingPaintExtent,
                role: PhantomClipRole.exit,
              );
        lowest = _raisedByPart(
          lowest,
          top: top,
          bottom: top + child.size.height,
          clip: clip,
        );
      }
    }

    final count = controller.visibleNodeCount;
    if (count > 0) {
      final orderNids = controller.orderNidsView;
      final visible = controller.visibleNodes;
      var index = _findFirstVisibleIndex(regionEnd);
      while (index >= 0) {
        _debugPaintedBottomVisits++;
        final nid = orderNids[index];
        if (_structuralOffsetAt(index, nid) < regionEnd &&
            controller.getFlipSlideDeltaNid(nid) == 0.0 &&
            controller.getSlideDeltaXNid(nid) == 0.0) {
          lowest = _raisedByVisibleRow(
            lowest,
            nid: nid,
            key: visible[index],
            viewport: viewport,
          );
          break;
        }
        index--;
      }
    }
    return lowest;
  }

  /// [lowest] raised, for [_lowestPaintedBottom], to the bottom of the
  /// painted part of the visible row [nid] with key [key]: nothing for a
  /// sticky row or a row with no box; otherwise the slot `_paintRow`
  /// paints the row in, from its live edge base on [viewport] for an edge
  /// ghost whose FLIP or X delta runs, cut by its entry clip.
  double _raisedByVisibleRow(
    double lowest, {
    required int nid,
    required TKey key,
    required ViewportSnapshot viewport,
  }) {
    if (_sticky.isSticky(nid)) {
      return lowest;
    }
    final child = _children[key];
    if (child == null) {
      return lowest;
    }
    final parentData = child.parentData! as SliverTreeParentData;
    final top = _paintedTopOf(
      nid: nid,
      key: key,
      structuralTop: parentData.layoutOffset,
      ghostViewport: _paintsAsEdgeGhost(key, nid) ? viewport : null,
    );
    final extent = parentData.visibleExtent;
    final height = controller.isAnimatingNid(nid) && extent < child.size.height
        ? extent
        : child.size.height;
    return _raisedByPart(
      lowest,
      top: top,
      bottom: top + height,
      clip: _resolvePhantomAnchorBounds(
        nid: nid,
        paintedY: top - constraints.scrollOffset,
        offset: Offset.zero,
        remainingPaintExtent: constraints.remainingPaintExtent,
        role: PhantomClipRole.entry,
      ),
    );
  }

  /// [lowest] raised, for [_lowestPaintedBottom], to the bottom of the part
  /// of the box from [top] to [bottom], in sliver scroll space, that lies
  /// in the paint region and, when [clip] is given, in [clip]; [lowest]
  /// when that part is empty or ends above it. [clip] is in sliver paint
  /// space, as [_resolvePhantomAnchorBounds] returns it.
  double _raisedByPart(
    double lowest, {
    required double top,
    required double bottom,
    required Rect? clip,
  }) {
    final scrollOffset = constraints.scrollOffset;
    var partTop = math.max(top, scrollOffset);
    var partBottom = math.min(
      bottom,
      scrollOffset + constraints.remainingPaintExtent,
    );
    if (clip != null) {
      partTop = math.max(partTop, clip.top + scrollOffset);
      partBottom = math.min(partBottom, clip.bottom + scrollOffset);
    }
    if (partBottom > partTop && partBottom > lowest) {
      return partBottom;
    }
    return lowest;
  }

  /// The settled top (sliver scroll space) each anchor of [exits] has
  /// after this layout's measurement, by the anchor's nid: the prefix sum
  /// of [TreeController.getEstimatedExtentNid], the formula of
  /// [snapshotSettledVisibleOffsets]. One walk up to the lowest anchor.
  Map<int, double> _settledTopsOfAnchors(
    List<({TKey key, double tuck})> exits,
    Map<TKey, _ExitGhost<TKey>> records,
  ) {
    final anchorIndices = <int>{};
    var lastIndex = -1;
    for (final exit in exits) {
      final record = records[exit.key];
      if (record == null || !record.clipped) continue;
      final anchorNid = controller.nidOf(record.anchor);
      if (anchorNid < 0) continue;
      final index = controller.visibleIndexOfNid(anchorNid);
      if (index < 0) continue;
      anchorIndices.add(index);
      if (index > lastIndex) lastIndex = index;
    }
    final tops = <int, double>{};
    final orderNids = controller.orderNidsView;
    var settled = 0.0;
    for (int i = 0; i <= lastIndex; i++) {
      final nid = orderNids[i];
      if (anchorIndices.contains(i)) {
        tops[nid] = settled;
      }
      settled += controller.getEstimatedExtentNid(nid);
    }
    return tops;
  }

  // Edge-ghost lifecycle (prune, re-evaluate, re-promote, direction-
  // flip, install, normalize) lives in `GhostRegistry`
  // (`_ghost_registry.dart`). Render calls into `_composer.ghosts.X`
  // from the consume path and the pre-Pass-1 scroll-changed branch.

  double _currentExtentOfKey(TKey key) {
    final nid = controller.nidOf(key);
    return nid >= 0 ? controller.getCurrentExtentNid(nid) : 0.0;
  }

  /// Builds a [ViewportSnapshot] describing the layout's current
  /// viewport state. Reads `constraints.scrollOffset`, the sliver's
  /// `viewportMainAxisExtent`, and the controller's live overhang
  /// setting. Cheap to call and intended to be used at every entry to
  /// the slide pipeline so capture-time vs current-time questions are
  /// expressed against an explicit viewport rather than scattered
  /// scroll-offset arithmetic.
  ///
  /// Caller must guarantee [constraints] is set (i.e. `performLayout`
  /// has begun, OR a layout has previously completed and `geometry`
  /// is non-null). External entry points (`beginSlideBaseline`) check
  /// `geometry != null` before calling.
  ///
  /// The snapshot is immutable, so the last one is returned again while
  /// its three inputs are unchanged: per-row readers (the entry clip's
  /// anchor base, hit testing, the paint transform) allocate nothing.
  ViewportSnapshot _currentViewportSnapshot() {
    final scrollOffset = constraints.scrollOffset;
    final paintExtent = constraints.viewportMainAxisExtent;
    final overhangPx = paintExtent * controller.slideClampOverhangViewports;
    final last = _lastViewportSnapshot;
    if (last != null &&
        last.scrollOffset == scrollOffset &&
        last.paintExtent == paintExtent &&
        last.overhangPx == overhangPx) {
      return last;
    }
    return _lastViewportSnapshot = ViewportSnapshot(
      scrollOffset: scrollOffset,
      paintExtent: paintExtent,
      overhangPx: overhangPx,
    );
  }

  /// The snapshot [_currentViewportSnapshot] last built.
  ViewportSnapshot? _lastViewportSnapshot;

  // Edge-ghost prune, install, re-evaluate, re-promote, direction-flip,
  // batch removal, viewport normalization, and live-base resolution all
  // live in `GhostRegistry` (see `_ghost_registry.dart`). Render-side
  // calls go through `_composer.ghosts.*` and `_composer.baseFor`.

  /// Step 8: ensure preserve-progress flag set for all active edge
  /// ghosts AND existing exit-phantom anchor ghosts. Set-only-true,
  /// the engine clears the flag implicitly when the slide entry is
  /// destroyed (settles, cancelled, replaced via composition).
  void _syncPreserveProgressFlags() {
    _composer.ghosts.syncPreserveProgressFlags();
    final anchors = _phantomExitGhosts;
    if (anchors != null) {
      for (final key in anchors.keys) {
        controller.markSlidePreserveProgress(key);
      }
    }
  }

  /// Reallocates sticky-precompute scratch arrays to fit the last
  /// precomputed count (or empty if zero). Call when the tree shrinks
  /// significantly and memory matters.
  void trimScratchArrays() => _sticky.trimScratchArrays();

  /// Pre-allocates sticky-precompute scratch arrays for [capacity] nodes.
  /// Useful when the tree size is known upfront to avoid incremental
  /// resizing.
  void resizeScratchArrays(int capacity) =>
      _sticky.resizeScratchArrays(capacity);

  /// Nodes explicitly pinned against eviction, regardless of cache
  /// region or animation state. Deliberately generic (not "the dragged
  /// key"): the render object stays ignorant of drag semantics and the
  /// set is reusable for any future retention need. Currently pinned by
  /// [TreeReorderController] for the lifetime of a drag session, the drag
  /// gesture's recognizer lives on the dragged row's own State, so evicting
  /// that row would orphan the session (its end/cancel callbacks could
  /// never fire).
  final Set<TKey> _pinnedNodes = <TKey>{};

  /// Pins [id] against eviction until [unpinNode]. Idempotent.
  @override
  void pinNode(TKey id) {
    _pinnedNodes.add(id);
  }

  /// Removes the eviction pin for [id]. Idempotent.
  @override
  void unpinNode(TKey id) {
    _pinnedNodes.remove(id);
  }

  // ──────── ReorderRenderPort surface (remaining members) ────────
  //
  // findRowAtPaintedY / pinNode / unpinNode / beginSlideBaseline are the
  // pre-existing methods above; these three exist so the reorder
  // controller never reads `geometry`/`constraints` (render protocol)
  // directly.

  @override
  bool get isLaidOut {
    return geometry != null;
  }

  @override
  double get precedingScrollExtent {
    // `constraints` is only readable once layout has begun; before the
    // first layout there is no preceding extent to speak of.
    if (geometry == null) {
      return 0.0;
    }
    return constraints.precedingScrollExtent;
  }

  @override
  double get crossAxisExtent {
    if (geometry == null) {
      return 0.0;
    }
    return constraints.crossAxisExtent;
  }

  @override
  double get crossAxisGlobalOrigin {
    // getTransformTo asserts `attached`, and there is no frame to speak
    // of before the first layout. The ancestor chain applies each
    // sliver's paint offset (a SliverPadding's cross-axis inset included)
    // and the viewport's own placement; taking only `.dx` is safe because
    // performLayout refuses every non-vertical, non-forward configuration.
    if (geometry == null || !attached) {
      return 0.0;
    }
    return MatrixUtils.transformPoint(getTransformTo(null), Offset.zero).dx;
  }

  @override
  bool drivesController(Object treeController) {
    return identical(_controller, treeController);
  }

  /// Whether the given node is retained by the current layout, i.e. it is
  /// explicitly pinned, in the cache region, a sticky header, or a
  /// phantom-exit ghost mid-FLIP. Read at the end of each layout to decide
  /// whether an off-screen child can be evicted
  /// ([_evictUnretainedChildren]). O(1) (Map containsKey + Set lookup), no
  /// allocation.
  bool isNodeRetained(TKey id) {
    if (_pinnedNodes.contains(id)) return true;
    // Phantom-exit ghosts: retain past visible-order purge so their
    // slide can finish. Removed from _phantomExitGhosts when their FLIP
    // slide settles (Step 0a's criterion is FLIP-only, so a HELD
    // make-room preview no longer extends this pin for the length of a
    // drag), after which the next layout's eviction releases the render
    // box normally.
    final ghosts = _phantomExitGhosts;
    if (ghosts != null && ghosts.containsKey(id)) return true;
    // Edge-anchor exit ghosts: retain so the parallel ghost paint pass
    // can render them. The row IS in visibleNodes (its structural is
    // still in the tree) but may sit outside the cache region; without
    // explicit retention here, layout admission would evict the child
    // and the ghost paint pass would have nothing to paint.
    if (_composer.ghosts.entryFor(id) != null) return true;
    final nid = _controller.nidOf(id);
    if (nid < 0) return false;
    if (nid < _inCacheRegionByNid.length && _inCacheRegionByNid[nid] != 0) {
      return true;
    }
    // Mid-flight FLIP slide: the engine has a live slide entry for this
    // nid (a non-zero slide delta in either axis is the externally-
    // observable proxy: the engine clears entries whose deltas both reach
    // 0, and a delta reaches 0 only when its clock completes). Retain so
    // paint can
    // continue to render the row at `structural + slideDelta` even when
    // the post-mutation structural Y has moved outside the cache region
    // (e.g. a re-moveTo mid-slide pushed the row far off-screen). Without
    // this, stale-eviction (gated only by `hasActiveAnimations`, which
    // excludes slides, see [TreeController.hasActiveAnimations] doc)
    // would drop the render box mid-slide, leaving the engine ticking a
    // slide for a child that no longer exists, so the row appears stuck
    // / vanishes during its visible transit through the viewport. Once
    // the slide settles (delta=0), this branch falls through and the
    // next eviction releases the box normally.
    // FLIP-only, for the reason spelled out in
    // [_evictUnretainedChildren]: a held preview offset
    // never decays, so the composed read retained every row a preview
    // touched for the whole drag. A preview-shifted row is admitted by
    // layout instead, so the cache-region check above already covers it.
    //
    // In fact the cache-region check above covers a mid-slide row too,
    // because overreach widens that region by the composed bound. This
    // clause is the belt to that braces; see the eviction gate's doc for
    // the measurement.
    if (_controller.getFlipSlideDeltaNid(nid) != 0.0 ||
        _controller.getSlideDeltaXNid(nid) != 0.0) {
      return true;
    }
    return _sticky.isSticky(nid);
  }

  /// Gets the child for the given node ID, or null if not present.
  RenderBox? getChildForNode(TKey id) => _children[id];

  /// A per-node snapshot of the painted position (in scroll-space) for every
  /// visible node. Painted y = structural y + that node's own slide delta,
  /// except for a folded parent a move dropped while revealing the rows it
  /// hid: its painted y is clamped to the space it stood in, as paint
  /// draws it shrinking there.
  ///
  /// Used as the "before" baseline for FLIP slide animation. Calling this
  /// again post-mutation produces the "after" baseline; the per-node
  /// difference is the new slide's start delta.
  ///
  /// Coordinate space: scroll-space, matching
  /// [SliverTreeParentData.layoutOffset].
  ///
  /// Slide deltas are paint-only: a node's delta shifts only that node's
  /// painted position and never contributes to the structural accumulator
  /// used for subsequent rows.
  ///
  /// O(N_visible). Walks [TreeController.visibleNodes] independently of
  /// [_nodeOffsetsByNid], so the result is correct even under the bulk-only
  /// fast path (where the nid-indexed array is not fresh for every node).
  Map<TKey, ({double y, double x})> snapshotVisibleOffsets() {
    return _snapshotVisibleOffsetsWithExtent().offsets;
  }

  /// [snapshotVisibleOffsets], also returning the structural total it
  /// summed. With [fillStructuralScratch] it writes each visible row's
  /// structural top into [_consumeStructuralScratch] by visible index.
  /// With [recordExtents] it returns, as `extents`, a new list of each visible
  /// row's current extent by visible index, as `nids`, by the same index, each
  /// visible row's nid, and as `measured`, by the same index, 1 for each row
  /// whose current extent is its measured extent with no extent animation
  /// running on it and 0 for every other row, and as `animating`, in ascending
  /// order, the visible index of each row an extent animation runs on, null
  /// when there is none; otherwise all four are null. The visible rows are the
  /// map's first keys, in visible order.
  /// With [recordBases] it returns, as `bases`, each key whose position is
  /// not its structural top with no slide, with the parts it made that
  /// position of (a [StagedBase]), or null when there is none; otherwise
  /// `bases` is null.
  ({
    Map<TKey, ({double y, double x})> offsets,
    double structuralExtent,
    Float64List? extents,
    Int32List? nids,
    Uint8List? measured,
    List<int>? animating,
    Map<TKey, StagedBase>? bases,
  })
  _snapshotVisibleOffsetsWithExtent({
    bool fillStructuralScratch = false,
    bool recordExtents = false,
    bool recordBases = false,
  }) {
    assert(
      geometry != null,
      "snapshotVisibleOffsets called before first layout",
    );
    debugSnapshotVisibleOffsetsCount++;
    // Hoist per-axis activity checks. The common case is no slides at
    // all (idle) or Y-only slides (same-depth reorders). Skip the
    // per-row delta reads in those cases.
    final hasSlides = controller.hasActiveSlides;
    final hasXSlides = hasSlides && controller.hasActiveXSlides;
    final result = <TKey, ({double y, double x})>{};
    double structural = 0.0;
    final visible = controller.visibleNodes;
    final orderNids = controller.orderNidsView;
    // Built only when edge ghosts exist: ghost rows paint at the LIVE
    // viewport edge, so the snapshot derives their painted Y from the
    // current viewport, not a frozen capture, to stay consistent with
    // what the edge-ghost paint pass paints, which composition needs
    // when a ghost row is re-mutated mid-slide.
    final ViewportSnapshot? viewportForGhosts = _composer.hasGhosts
        ? _currentViewportSnapshot()
        : null;
    final readsPaintedTop = hasSlides || viewportForGhosts != null;
    Float64List? scratch;
    if (fillStructuralScratch) {
      if (_consumeStructuralScratch.length < visible.length) {
        _consumeStructuralScratch = Float64List(visible.length);
      }
      scratch = _consumeStructuralScratch;
    }
    final extents = recordExtents ? Float64List(visible.length) : null;
    final nids = recordExtents ? Int32List(visible.length) : null;
    final measured = recordExtents ? Uint8List(visible.length) : null;
    List<int>? animating;
    Map<TKey, StagedBase>? bases;
    for (int i = 0; i < visible.length; i++) {
      final nid = orderNids[i];
      final key = visible[i];
      final slideX = hasXSlides ? controller.getSlideDeltaXNid(nid) : 0.0;
      final indent = controller.getIndent(key);
      scratch?[i] = structural;
      var y = structural;
      if (readsPaintedTop) {
        // _paintedTopOf's rule, with its parts kept for the base record.
        var base = structural;
        final edge = viewportForGhosts == null
            ? null
            : _composer.ghosts.entryFor(key)?.edge;
        if (edge != null) {
          base = viewportForGhosts!.baseForEdge(edge);
        }
        final slideY = _paintedSlideOf(nid: nid, base: base);
        y = base + slideY;
        final heldY = recordBases
            ? controller.getHeldPreviewDeltaNid(nid)
            : 0.0;
        if (recordBases &&
            (edge != null || slideY != 0.0 || slideX != 0.0 || heldY != 0.0)) {
          (bases ??= <TKey, StagedBase>{})[key] = (
            y: base,
            x: indent,
            slideY: slideY,
            flipY: controller.getFlipSlideDeltaNid(nid),
            heldY: heldY,
            slideX: slideX,
            edge: edge,
            exitRecord: false,
            order: i,
          );
        }
      }
      result[key] = (y: y, x: indent + slideX);
      final extent = controller.getCurrentExtentNid(nid);
      extents?[i] = extent;
      nids?[i] = nid;
      if (measured != null) {
        if (controller.isAnimatingNid(nid)) {
          (animating ??= <int>[]).add(i);
        } else if (controller.getMeasuredExtentNid(nid) != null) {
          measured[i] = 1;
        }
      }
      structural += extent;
    }
    // Augment with exit-ghost rows (visible-to-hidden reparents whose slide
    // is still in flight). Ghosts aren't in visibleNodes, they're
    // rendered in a separate pass anchored to a visible parent, but if
    // a ghost gets re-moved before its slide settles, the next staging
    // call MUST capture its current painted position. Otherwise the
    // baseline misses the ghost entirely and the new slide installs
    // from a wrong starting point, producing a visible snap.
    //
    // Painted position of a ghost = the SHARED Pass A.5 base
    // ([_exitGhostPaintedBaseScrollSpace]: settled anchor top minus the
    // direction-aware tuck, or the live viewport edge for edge-anchored
    // ghosts) + the ghost's own slideDelta. Using the anchor's LIVE
    // painted position here instead would disagree with what Pass A.5
    // actually paints by `anchorSlideDelta + tuck`, a visible snap of
    // exactly that many pixels on re-move.
    final ghosts = _phantomExitGhosts;
    if (ghosts != null) {
      // Reuse the same hoist as the visible loop. Settled-but-unpruned
      // ghosts have slide=0 either way, so skipping the read is safe.
      for (final entry in ghosts.entries) {
        final ghostKey = entry.key;
        // Skip if the key is already in the visible loop's result,
        // a ghost from a prior cycle whose key has been re-promoted to
        // visible is being handled via the standard path now. The
        // consume's lazy-prune will drop the stale ghost entry; until
        // then, prefer the structural entry over the ghost-derived one.
        if (result.containsKey(ghostKey)) continue;
        final base = _exitGhostPaintedBaseScrollSpace(
          ghostKey: ghostKey,
          ghost: entry.value,
        );
        if (base == null) continue; // unpaintable this frame
        final ghostNid = controller.nidOf(ghostKey);
        final ghostSlideY = hasSlides
            ? controller.getSlideDeltaNid(ghostNid)
            : 0.0;
        final ghostSlideX = hasXSlides
            ? controller.getSlideDeltaXNid(ghostNid)
            : 0.0;
        result[ghostKey] = (y: base.y + ghostSlideY, x: base.x + ghostSlideX);
        if (recordBases) {
          (bases ??= <TKey, StagedBase>{})[ghostKey] = (
            y: base.y,
            x: base.x,
            slideY: ghostSlideY,
            flipY: controller.getFlipSlideDeltaNid(ghostNid),
            heldY: controller.getHeldPreviewDeltaNid(ghostNid),
            slideX: ghostSlideX,
            edge: entry.value.edge,
            exitRecord: true,
            order: -1,
          );
        }
      }
    }
    return (
      offsets: result,
      structuralExtent: structural,
      extents: extents,
      nids: nids,
      measured: measured,
      animating: animating,
      bases: bases,
    );
  }

  /// A visible row's painted top in sliver scroll space: its base, an edge
  /// ghost's live edge base or else [structuralTop], plus the row's
  /// composed slide delta as [_droppedAnchorDelta] keeps it, measured
  /// against the row's current extent. The one per-row rule of the
  /// painted-truth snapshot, of the starts [_finishConsumedBaseline] gives
  /// the rows a baseline lacks, and of the painted parts
  /// [_lowestPaintedBottom] bounds the extent by.
  ///
  /// [ghostViewport] is null when no edge ghost exists, which spares the
  /// registry lookup. [flipDelta], when given, stands in for the row's
  /// FLIP delta, for a delta the caller has decided but not yet handed to
  /// the engine.
  double _paintedTopOf({
    required int nid,
    required TKey key,
    required double structuralTop,
    ViewportSnapshot? ghostViewport,
    double? flipDelta,
  }) {
    var base = structuralTop;
    if (ghostViewport != null) {
      final entry = _composer.ghosts.entryFor(key);
      if (entry != null) {
        base = ghostViewport.baseForEdge(entry.edge);
      }
    }
    return base + _paintedSlideOf(nid: nid, base: base, flipDelta: flipDelta);
  }

  /// What the visible row [nid]'s slide adds to its painted top when it
  /// paints from [base]: its composed slide delta, or [flipDelta] plus its
  /// held make-room offset when [flipDelta] is given, as
  /// [_droppedAnchorDelta] keeps it, measured against the row's current
  /// extent.
  double _paintedSlideOf({
    required int nid,
    required double base,
    double? flipDelta,
  }) {
    final delta = flipDelta == null
        ? controller.getSlideDeltaNid(nid)
        : flipDelta + controller.getHeldPreviewDeltaNid(nid);
    return _paintedSlideFrom(nid: nid, base: base, delta: delta);
  }

  /// What the composed slide delta [delta] adds to the visible row [nid]'s
  /// painted top when it paints from [base], as [_droppedAnchorDelta]
  /// keeps it, measured against the row's current extent.
  double _paintedSlideFrom({
    required int nid,
    required double base,
    required double delta,
  }) {
    if (_droppedAnchors == null) {
      return delta;
    }
    return _droppedAnchorDelta(
      nid: nid,
      structuralTop: base,
      slideDelta: delta,
      visibleExtent: controller.getCurrentExtentNid(nid),
    );
  }

  /// Whether Pass A.6 paints the visible row [nid] with key [key] as an
  /// edge ghost: the row holds a [GhostRegistry] entry and its FLIP Y delta
  /// or its X delta runs. Pass A skips exactly these rows, and
  /// [applyPaintTransform], the extent bound and the entry clip place them
  /// at their live edge base, so all of them ask here. FLIP-only, as
  /// `GhostRegistry.pruneSettled` reaps: a held make-room offset on a
  /// FLIP-settled ghost leaves it to Pass A at its structural top.
  bool _paintsAsEdgeGhost(TKey key, int nid) {
    return _composer.ghosts.entryFor(key) != null &&
        (controller.getFlipSlideDeltaNid(nid) != 0.0 ||
            controller.getSlideDeltaXNid(nid) != 0.0);
  }

  /// The base, in sliver scroll space, that the visible row [nid] with key
  /// [key] paints from: the live viewport edge while it paints as an edge
  /// ghost ([_paintsAsEdgeGhost]), else [layoutOffset], its structural
  /// top.
  double _paintBaseOf({
    required TKey key,
    required int nid,
    required double layoutOffset,
  }) {
    if (!_composer.hasGhosts || !_paintsAsEdgeGhost(key, nid)) {
      return layoutOffset;
    }
    return _composer.baseFor(key, _currentViewportSnapshot())!;
  }

  /// [slideDelta], the composed delta a row with structural top
  /// [structuralTop] and current extent [visibleExtent] paints with, kept
  /// so the row's slot never reaches below the box it stood in when the
  /// row is a dropped parent: one [_droppedAnchors] records and still
  /// exiting. The slot's top is free to rise, so the parent shrinks inside
  /// that box rather than sliding out of it. Unchanged for any other row,
  /// and for a row sticky this frame, which paints from the sticky pass.
  ///
  /// Read by [_paintRow], [applyPaintTransform]'s row branch, the entry
  /// clip in [_resolvePhantomAnchorBounds] and [_paintedTopOf], so the
  /// row, its transform, the rows it hides, the next baseline and the
  /// extent bound all see one painted top.
  double _droppedAnchorDelta({
    required int nid,
    required double structuralTop,
    required double slideDelta,
    required double visibleExtent,
  }) {
    final records = _droppedAnchors;
    if (records == null || !controller.isExitingNid(nid)) {
      return slideDelta;
    }
    final key = controller.keyOfNid(nid);
    if (key == null) {
      return slideDelta;
    }
    final record = records[key];
    if (record == null || _sticky.isSticky(nid)) {
      return slideDelta;
    }
    return _deltaInsideDroppedBox(
      record,
      structuralTop: structuralTop,
      slideDelta: slideDelta,
      visibleExtent: visibleExtent,
    );
  }

  /// The largest delta not above [slideDelta] that keeps a slot of
  /// [visibleExtent] at [structuralTop] from reaching below [record]'s box.
  static double _deltaInsideDroppedBox(
    ({double top, double extent}) record, {
    required double structuralTop,
    required double slideDelta,
    required double visibleExtent,
  }) {
    return math.min(
      slideDelta,
      record.top + record.extent - visibleExtent - structuralTop,
    );
  }

  /// Releases the [_droppedAnchors] records whose parent is no longer
  /// dropped. A freed parent's record goes. A parent re-added before its
  /// exit ended first takes, as its FLIP start delta, the delta it was
  /// painted with against the last layout's parentData, so it keeps the
  /// top it was painted at; its record then goes with every
  /// [_phantomClipAnchors] entry that names it, since a parent no longer
  /// dropped hides nothing, and its revealed rows paint whole from this
  /// layout on.
  ///
  /// Runs after Step 0a, before anything reads a record in this layout.
  void _pruneDroppedAnchors() {
    final records = _droppedAnchors;
    if (records == null) {
      return;
    }
    Map<int, double>? startDeltas;
    Set<TKey>? restored;
    records.removeWhere((key, record) {
      final nid = controller.nidOf(key);
      if (nid < 0) {
        return true;
      }
      if (controller.isPendingDeletion(key)) {
        return false;
      }
      final child = _children[key];
      if (child != null) {
        final parentData = child.parentData! as SliverTreeParentData;
        final delta = controller.getSlideDeltaNid(nid);
        final painted = _deltaInsideDroppedBox(
          record,
          structuralTop: _paintBaseOf(
            key: key,
            nid: nid,
            layoutOffset: parentData.layoutOffset,
          ),
          slideDelta: delta,
          visibleExtent: parentData.visibleExtent,
        );
        if (painted != delta) {
          (startDeltas ??= <int, double>{})[nid] =
              painted - controller.getHeldPreviewDeltaNid(nid);
        }
      }
      (restored ??= <TKey>{}).add(key);
      return true;
    });
    if (records.isEmpty) {
      _droppedAnchors = null;
    }
    final released = restored;
    if (released != null) {
      final clips = _phantomClipAnchors;
      if (clips != null) {
        clips.removeWhere((_, anchor) {
          return released.contains(anchor);
        });
        if (clips.isEmpty) {
          _phantomClipAnchors = null;
        }
      }
    }
    final deltas = startDeltas;
    if (deltas != null) {
      controller.rebaseSlidesNid(deltas);
    }
  }

  /// Scroll-space base position (y BEFORE adding the ghost's own slide
  /// delta, x BEFORE adding the ghost's own X slide delta) that Pass A.5
  /// paints exit ghost [ghostKey] at. Single source of truth for the
  /// paint pass AND for [snapshotVisibleOffsets]'s ghost augmentation: a
  /// ghost re-moved mid-slide stages its next baseline from the snapshot,
  /// so any disagreement between the two formulas becomes a visible t=0
  /// snap of exactly that many pixels.
  ///
  /// Both come from the record's kind, the one its consume-time
  /// destination took, so the ghost starts where it stood.
  /// - Clipped record: the anchor's **settled** top minus the
  ///   direction-aware tuck; x is the anchor's live painted indent plus
  ///   its X slide, so the ghost follows the anchor it converges on.
  ///   "Settled" means where the anchor comes to REST once its FLIP delta
  ///   has decayed to zero, which is NOT the same as "structural": a
  ///   make-room preview offset is HELD rather than decaying
  ///   (`_reorder_preview_engine.dart`), so it is part of the resting
  ///   position and the base must carry it. The two branches therefore
  ///   SPLIT the composed delta exactly, rather than choosing a half of
  ///   it:
  ///     - sticky-pinned anchor: `info.pinnedY + constraints.scrollOffset`,
  ///       with NO preview term. Pass B paints a pinned header at
  ///       `pinnedY` with no slide delta at all, and [_anchorPaintedBounds]
  ///       returns that same pinned band, so a preview term here would
  ///       desync the base from the EXIT clip that consumes it.
  ///     - otherwise: `layoutOffset +
  ///       TreeController.getHeldPreviewDeltaNid(anchorNid)`, i.e.
  ///       structural PLUS the anchor's HELD preview, EXCLUDING the
  ///       anchor's own FLIP delta. (That accessor returns 0.0 for an
  ///       unregistered nid, so the `anchorNid < 0` case needs no separate
  ///       guard.) Adding the FLIP half instead would make an ADJACENT
  ///       ghost double-count its anchor's slide and jump by
  ///       `anchorSlideDelta + tuck` at t=0, which is the failure this
  ///       shared base was written to prevent (see the ghost-augmentation
  ///       commentary in [snapshotVisibleOffsets]).
  ///   Because `getSlideDeltaNid == getFlipSlideDeltaNid +
  ///   getHeldPreviewDeltaNid` holds by construction, this settled top and
  ///   the EXIT clip's LIVE band (which stays COMPOSED, see
  ///   [_anchorPaintedBounds]) differ by exactly the anchor's FLIP delta
  ///   and never by a preview offset. See the Pass A.5 clip commentary for
  ///   the paint-side half of the same statement.
  /// - Edge record, one with a persisted [ViewportEdge]: the LIVE viewport
  ///   edge base, whether or not the anchor is mounted. An anchor built
  ///   in the cache region past that edge would otherwise move the base
  ///   off the edge the destination was aimed at. x is the anchor's
  ///   indent alone, as that destination took it: the ghost slides off
  ///   screen with no anchor to follow, and an X slide the same batch
  ///   gives the anchor would otherwise shift its start. An edge record
  ///   whose anchor is freed keeps the ghost's own indent.
  ///
  /// Returns null when the ghost cannot be painted this frame (freed key,
  /// truly orphaned anchor), callers skip the entry.
  ({double y, double x})? _exitGhostPaintedBaseScrollSpace({
    required TKey ghostKey,
    required _ExitGhost<TKey> ghost,
    ViewportSnapshot? viewport,
  }) {
    final ghostNid = controller.nidOf(ghostKey);
    if (ghostNid < 0) return null;
    final anchorKey = ghost.anchor;
    final anchorNid = controller.nidOf(anchorKey);
    final edge = ghost.edge;
    if (edge != null) {
      // Callers iterating many ghosts pass a hoisted [viewport], so this
      // branch reads no snapshot per ghost.
      return (
        y: (viewport ?? _currentViewportSnapshot()).baseForEdge(edge),
        x: anchorNid >= 0
            ? controller.getIndentNid(anchorNid)
            : controller.getIndent(ghostKey),
      );
    }
    final anchorChild = getChildForNode(anchorKey);
    if (anchorChild == null) return null;
    final anchorParentData = anchorChild.parentData;
    if (anchorParentData is! SliverTreeParentData) return null;
    final anchorSlideX = (controller.hasActiveXSlides && anchorNid >= 0)
        ? controller.getSlideDeltaXNid(anchorNid)
        : 0.0;
    final anchorPinnedInfo = anchorNid >= 0
        ? _sticky.infoForNid(anchorNid)
        : null;
    // pinnedY is paint-space (viewport-relative); convert back to
    // scroll-space so both consumers can subtract their own frame's
    // scrollOffset (paint) or use the value directly (snapshot).
    final double settledTopScrollSpace = anchorPinnedInfo != null
        ? anchorPinnedInfo.pinnedY + constraints.scrollOffset
        : anchorParentData.layoutOffset +
              controller.getHeldPreviewDeltaNid(anchorNid);
    final tuck = _exitTuckFor(
      ghostNid: ghostNid,
      anchorKey: anchorKey,
      slidUp: ghost.slidUp,
    );
    return (
      y: settledTopScrollSpace - tuck,
      x: anchorParentData.indent + anchorSlideX,
    );
  }

  /// Internal contract: exit-anchor destination resolution only.
  ///
  /// Returns the **settled** ("FLIP after") y/x for every currently visible
  /// row: the prefix-sum of each row's FULL extent
  /// ([TreeController.getEstimatedExtentNid]) rather than its current/animated
  /// extent ([TreeController.getCurrentExtentNid]). Unlike
  /// [snapshotVisibleOffsets] this is NOT a painted position, it deliberately
  /// OMITS slide deltas and edge-ghost overrides, because its only consumer is
  /// the exit-phantom destination injection in [_consumeSlideBaselineIfAny],
  /// which needs the position the anchor *will* land at once all in-flight
  /// extent animations settle.
  ///
  /// Why full extents: when a sibling row above the anchor is mid-enter (e.g.
  /// an empty-state placeholder growing extent `0 to full`), the current-extent
  /// prefix-sum under-counts the anchor's destination, collapsing the exit
  /// slide distance to `~0`. The settled prefix-sum is stable against that
  /// transient and yields the correct FLIP "after" target.
  ///
  /// Walks [TreeController.visibleNodes] / [TreeController.orderNidsView] in
  /// the same index-aligned order as [snapshotVisibleOffsets] (including
  /// pending-deletion rows, which contribute their full extent), so the two
  /// snapshots stay key-consistent. Does NOT augment with exit-ghost rows,
  /// the anchor we read is always a visible row by construction of the
  /// exit-phantom path. Pure read; writes nothing. O(N_visible).
  Map<TKey, ({double y, double x})> snapshotSettledVisibleOffsets() {
    assert(
      geometry != null,
      "snapshotSettledVisibleOffsets called before first layout",
    );
    final result = <TKey, ({double y, double x})>{};
    double structural = 0.0;
    final visible = controller.visibleNodes;
    final orderNids = controller.orderNidsView;
    for (int i = 0; i < visible.length; i++) {
      final nid = orderNids[i];
      final key = visible[i];
      result[key] = (y: structural, x: controller.getIndent(key));
      structural += controller.getEstimatedExtentNid(nid);
    }
    return result;
  }

  /// Debug-only: rows examined by the last [findRowAtPaintedY] call
  /// (bounded-scan phases 1 to 3, the full-scan loop length, or the fast
  /// path's forward/backward walk). Pins the bounded path's O(window)
  /// contract against routing re-widening.
  int debugLastFindRowIterationCount = 0;

  /// Debug-only: whether the last [findRowAtPaintedY] call with active
  /// composed deltas took the exact full-scan fallback (true) or the
  /// bounded window scan (false). Untouched by no-delta fast-path calls.
  bool debugLastFindRowUsedFullScan = false;

  /// Debug-only: whether the last layout's cache-region admission ran on
  /// the BULK arm, deciding from a [BulkAdmissionView] over the
  /// precomputed cumulatives (true), or on the non-bulk arm, deciding from
  /// the per-nid offset and extent slots (false). Both arms run
  /// [LayoutAdmissionPolicy.admit]; this pins which one a test exercised.
  bool debugLastLayoutUsedBulkAdmission = false;

  /// Debug-only: a row that paint SKIPS for want of a render box must not
  /// be one the user can see.
  ///
  /// Paint reaches rows out to the overreach-widened bound, and skipping
  /// an unbuilt one is normal out there. Inside the viewport it is not:
  /// the row is transiting where the user is looking and simply does not
  /// appear, which is a hole that survives until something else triggers
  /// a layout. Every way of producing that hole ends here, so this is
  /// the one place worth checking, whatever the cause upstream:
  /// admission that did not widen for a composed offset (see
  /// [admittedSlideBound]), or an eviction that dropped a row whose
  /// slide was between settling and re-installing, which is the hazard
  /// [_evictUnretainedChildren]'s FLIP gate exists to prevent and which no
  /// test otherwise pins.
  ///
  /// Checked on every frame, slides or not: admission builds every row its
  /// paint floor covers wherever the viewport shows it, carrying the floor
  /// past animating rows ([LayoutAdmissionPolicy.admitPaintFloorFrom]), and
  /// the layout applies the floor again on the heights it has just
  /// measured ([_admitRowsMeasurementBroughtOnScreen]), so no frame may
  /// show such a hole. Scoped to the rows admission promises to build on
  /// screen
  /// ([LayoutAdmissionPolicy.paintFloorCovers]): a row whose extent
  /// animates is left to the budget views, so the entering rows of a large
  /// expand stay unbuilt while they sit on screen at small extents, by
  /// design rather than as a hole.
  bool _debugAssertUnbuiltRowIsOffScreen({
    required int i,
    required int nid,
    required TKey nodeId,
  }) {
    if (controller.isPendingDeletion(nodeId)) {
      return true;
    }
    if (!_admission.paintFloorCovers(nid)) {
      return true;
    }
    final painted =
        _structuralOffsetAt(i, nid) + controller.getSlideDeltaNid(nid);
    final extent = _nodeExtentsByNid[nid];
    final viewportTop = constraints.scrollOffset;
    final viewportBottom = viewportTop + constraints.remainingPaintExtent;
    final onScreen = painted + extent > viewportTop && painted < viewportBottom;
    assert(
      !onScreen,
      "Row $nodeId paints at $painted (extent $extent) inside the viewport "
      "[$viewportTop, $viewportBottom) with no render box, so it leaves a "
      "hole until the next layout. Either layout did not admit it against "
      "its composed offset, or it was evicted while its slide was between "
      "settling and re-installing.",
    );
    return true;
  }

  /// Whether the per-nid offset/extent arrays and the bulk cumulatives
  /// describe the CURRENT visible order.
  ///
  /// Both are written only by `performLayout` (the structure stamp and
  /// the cumulative's element count are stamped there), so they go stale
  /// for exactly one window: between a structural mutation and the next
  /// layout. Nothing inside a frame can observe that window, but the
  /// gesture-time readers below can, because a pointer event is
  /// delivered between frames. Every reader that indexes those caches
  /// has to ask this first and fall back to the cache-free full scan.
  bool get _rowGeometryIsFresh {
    return controller.structureGeneration == _lastStructureGeneration &&
        !(_bulkCumulativesValid &&
            _bulkCumulativesCount != controller.visibleNodeCount);
  }

  /// Finds the first live (non-pending-deletion) visible row whose painted
  /// scroll-space range `[paintedOffset, paintedOffset + extent)` contains
  /// [scrollY], falling back to the last live row when [scrollY] sits past
  /// the bottom of the tree. Returns null when the visible order is empty or
  /// every entry is pending-deletion.
  ///
  /// Rows a held make-room preview has LIFTED (M11:
  /// [TreeController.previewLiftedStartIndex] and [previewLiftedCount])
  /// are skipped by all three branches exactly like pending-deletion
  /// rows: they are laid out but not painted, so the row PAINTED over
  /// their band is the answer. The fast path needs the skip too: an
  /// own-slot hover installs no offsets, so `hasActiveSlides` is false
  /// while the row is still hidden.
  ///
  /// Painted offsets include the node's composed slide delta (FLIP engine
  /// + make-room preview), matching what [snapshotVisibleOffsets] would
  /// return, but without allocating an O(N) map. Designed for
  /// [TreeReorderController], which polls the hovered row every pointer
  /// move and every autoscroll tick.
  ///
  /// Routing: three branches:
  ///
  /// 1. **No composed deltas** ([TreeController.hasActiveSlides] false):
  ///    O(log N) binary search on structural offsets plus a forward scan
  ///    to skip pending-deletion rows. The make-room preview is a HELD
  ///    offset, so during a widget-driven drag this branch is never
  ///    taken: the preview keeps `hasActiveSlides` true from the first
  ///    resolve to release. (The historical "slides only overlap a drag
  ///    for at most slideDuration" rationale predated the preview composition
  ///    and routed every drag resolve to the O(N) scan.)
  /// 2. **Exact full scan** ([_findRowFullScan], O(N) over controller
  ///    truth) when a bounded-scan precondition fails: edge ghosts exist
  /// (ghost rows paint at the live viewport edge, unbounded by plus or minus D,
  ///    and ghost pruning keys on the COMPOSED delta, so a held preview
  ///    can retain settled ghosts for an entire back-to-back drag); the
  ///    last layout was bulk-only (per-nid offsets stale off-cache); or
  ///    a structural mutation has not been laid out yet (per-nid offsets
  ///    stale, the full scan computes from controller truth and is
  ///    immune).
  /// 3. **Bounded window scan** ([_findRowBoundedScan], O(window)), the
  ///    steady state of every drag. `painted = structural + delta` with
  ///    `|delta| <= D =` [TreeController.composedSlideAbsDeltaBound], so
  ///    only rows whose structural span intersects `[scrollY - D,
  ///    scrollY + D]` need exact testing; any live row past the window
  ///    matches trivially, and the fallback is tracked inside the scan.
  ///    Extents read the layout-stamped arrays, at most one frame behind
  ///    controller truth during extent animations (extent ticks force
  ///    relayout every frame), the same staleness class [_liveRowAt]
  ///    already accepts.
  @override
  ({TKey key, double paintedOffset, double extent})? findRowAtPaintedY(
    double scrollY,
  ) {
    final visible = controller.visibleNodes;
    if (visible.isEmpty) return null;

    if (controller.hasActiveSlides) {
      // Bounded-scan preconditions: no ghost bases, and per-nid
      // offset/extent arrays fresh for ALL visible rows (last layout was
      // non-bulk and newer than the last structural mutation). The
      // `controller.visibleNodes` read above flushed any batch-deferred
      // generation bump, so the stamp comparison sees post-flush truth.
      if (_composer.hasGhosts ||
          _lastFrameUsedBulkCumulatives ||
          !_rowGeometryIsFresh) {
        debugLastFindRowUsedFullScan = true;
        return _findRowFullScan(scrollY, visible);
      }
      debugLastFindRowUsedFullScan = false;
      return _findRowBoundedScan(scrollY, visible);
    }

    // Same staleness window as the slide branch above, and the same
    // answer: the full scan reads extents and deltas from the controller
    // rather than from the layout-stamped caches, so it is correct on a
    // frame the caches do not describe. Without this the binary search
    // in [_findFirstVisibleIndex] and the cumulative read in
    // [_liveRowAt] index the PREVIOUS order: a bulk cumulative shorter
    // than the new visible count throws, and a recycled nid's offset
    // slot answers with its previous occupant's position.
    if (!_rowGeometryIsFresh) {
      debugLastFindRowUsedFullScan = true;
      return _findRowFullScan(scrollY, visible);
    }

    // Fast path: no composed deltas, painted offset == structural offset.
    debugLastFindRowUsedFullScan = false;
    debugLastFindRowIterationCount = 0;
    final liftStart = controller.previewLiftedStartIndex;
    final liftEnd = liftStart < 0
        ? -1
        : liftStart + controller.previewLiftedCount;
    final startIdx = _findFirstVisibleIndex(scrollY);
    for (int i = startIdx; i < visible.length; i++) {
      debugLastFindRowIterationCount++;
      final key = visible[i];
      if (controller.isPendingDeletion(key)) continue;
      if (i >= liftStart && i < liftEnd) continue;
      return _liveRowAt(i, key);
    }
    // Past the end (or every trailing row is pending-deletion), walk back
    // for the last live row.
    for (int i = visible.length - 1; i >= 0; i--) {
      debugLastFindRowIterationCount++;
      final key = visible[i];
      if (controller.isPendingDeletion(key)) continue;
      if (i >= liftStart && i < liftEnd) continue;
      return _liveRowAt(i, key);
    }
    return null;
  }

  /// Where [key] is painted, sliver-local. See [ReorderRenderPort].
  ///
  /// Delegates to [_anchorPaintedBounds], which already substitutes the
  /// pinned band for a sticky-pinned key and falls back to the structural
  /// band otherwise, then converts PAINT space to sliver-local by adding
  /// back `constraints.scrollOffset`. Mixing those two spaces yields an
  /// error that is invisible while scrolled to the top, which is exactly
  /// the shape of the bug this member exists to fix.
  ///
  /// Call-phase note, and this is one of the two GESTURE-time callers
  /// [_anchorPaintedBounds]'s call-phase bullet admits (the other is
  /// `_computeA7Anchors`, reached from `hitTestChildren`). This runs at
  /// GESTURE time, which is neither layout nor paint, so `_sticky` holds
  /// the last PAINTED frame's values. That is not a tolerated staleness:
  /// it is precisely the geometry the user was looking at when they
  /// pressed, which is what grab capture wants. The rule stands for
  /// layout-time callers (`_consumeSlideBaselineIfAny`), where `_sticky`
  /// predates this frame's recompute and would be genuinely wrong.
  @override
  ({double paintedOffset, double extent})? paintedRowBounds(TKey key) {
    final bounds = _anchorPaintedBounds(key);
    if (bounds == null) {
      return null;
    }
    return (
      paintedOffset: bounds.top + constraints.scrollOffset,
      extent: bounds.height,
    );
  }

  /// The pinned header whose painted band contains [scrollY]. See
  /// [ReorderRenderPort]. Scans `_sticky.headers` shallowest-first (the
  /// list is ordered root to leaf) and converts paint space to
  /// sliver-local by adding `constraints.scrollOffset`, the same
  /// conversion [paintedRowBounds] performs. A gesture-time caller, so
  /// `_sticky` holds the last PAINTED frame's values, which is the
  /// geometry the user is looking at (see [paintedRowBounds]).
  ///
  /// Filters pending-deletion rows and nothing else: NOT the make-room
  /// lifted range [findRowAtPaintedY] skips (L21's Decision). A drag
  /// started on a pinned header lifts that very header, and skipping it
  /// would hand the probe back to the content beneath the strip; the
  /// own-slot answer is the correct state, and a pinned strict descendant
  /// of the dragged row is refused by the resolver's cycle filter anyway,
  /// a null target that holds the current gap. The lifted skip belongs to
  /// lookups that walk the VISIBLE ORDER; this one walks the sticky set.
  @override
  ({TKey key, double paintedOffset, double extent})? findPinnedRowAtPaintedY(
    double scrollY,
  ) {
    final headers = _sticky.headers;
    if (headers.isEmpty) {
      return null;
    }
    final paintY = scrollY - constraints.scrollOffset;
    for (final sticky in headers) {
      if (paintY < sticky.pinnedY) continue;
      if (paintY >= sticky.pinnedY + sticky.extent) continue;
      if (controller.isPendingDeletion(sticky.nodeId)) continue;
      return (
        key: sticky.nodeId,
        paintedOffset: sticky.pinnedY + constraints.scrollOffset,
        extent: sticky.extent,
      );
    }
    return null;
  }

  /// Test-only oracle access to [_findRowFullScan], so equivalence tests
  /// can compare the bounded scan's routing result against the exact
  /// full-scan answer for the same [scrollY] with zero drift risk.
  @visibleForTesting
  ({TKey key, double paintedOffset, double extent})? debugFindRowFullScan(
    double scrollY,
  ) {
    final visible = controller.visibleNodes;
    if (visible.isEmpty) {
      return null;
    }
    return _findRowFullScan(scrollY, visible);
  }

  /// Exact O(N) fallback for [findRowAtPaintedY]: index-order scan over
  /// CONTROLLER truth (current extents accumulated per row, live composed
  /// deltas, ghost-base substitution). Correct in every state, including
  /// stale layout offsets and edge-ghost bases, at full-scan cost.
  ({TKey key, double paintedOffset, double extent})? _findRowFullScan(
    double scrollY,
    List<TKey> visible,
  ) {
    TKey? lastLiveKey;
    double lastLiveOffset = 0.0;
    double lastLiveExtent = 0.0;
    double structural = 0.0;
    final orderNids = controller.orderNidsView;
    final hasEdgeGhosts = _composer.hasGhosts;
    // Lazy: only build viewport snapshot if there are ghosts to
    // resolve. Edge ghosts paint at the LIVE viewport edge.
    final ViewportSnapshot? viewportForGhosts = hasEdgeGhosts
        ? _currentViewportSnapshot()
        : null;
    debugLastFindRowIterationCount = 0;
    final liftStart = controller.previewLiftedStartIndex;
    final liftEnd = liftStart < 0
        ? -1
        : liftStart + controller.previewLiftedCount;
    for (int i = 0; i < visible.length; i++) {
      debugLastFindRowIterationCount++;
      final nid = orderNids[i];
      final key = visible[i];
      final extent = controller.getCurrentExtentNid(nid);
      final slide = controller.getSlideDeltaNid(nid);
      // Edge-ghost rows paint at `liveBaseY + slide`, not at
      // `structural + slide`. Substitute so drag-target lookup lands
      // on the correct ghost row, by paint's predicate.
      final ghostBase = hasEdgeGhosts && _paintsAsEdgeGhost(key, nid)
          ? _composer.baseFor(key, viewportForGhosts!)
          : null;
      final paintedOffset = ghostBase != null
          ? ghostBase + slide
          : structural + slide;
      // A lifted row still occupies layout space (it accumulates below)
      // but is neither an answer nor a fallback, so the guard is on the
      // inclusion, not on the loop body.
      final lifted = i >= liftStart && i < liftEnd;
      if (!lifted && !controller.isPendingDeletion(key)) {
        if (scrollY < paintedOffset + extent) {
          return (key: key, paintedOffset: paintedOffset, extent: extent);
        }
        lastLiveKey = key;
        lastLiveOffset = paintedOffset;
        lastLiveExtent = extent;
      }
      structural += extent;
    }
    if (lastLiveKey == null) return null;
    return (
      key: lastLiveKey,
      paintedOffset: lastLiveOffset,
      extent: lastLiveExtent,
    );
  }

  /// Bounded window scan for [findRowAtPaintedY], the steady-drag path.
  ///
  /// Preconditions (enforced by the caller's routing): no edge ghosts,
  /// `!_lastFrameUsedBulkCumulatives` (so [_nodeOffsetsByNid] /
  /// [_nodeExtentsByNid] are fully populated and [_findFirstVisibleIndex]
  /// binary-searches the same arrays, one offset source per call), and
  /// no structural mutation since the last layout.
  ///
  /// With `D = composedSlideAbsDeltaBound` and rows contiguous in
  /// structural space:
  /// - rows before the seed have `structuralEnd <= scrollY - D`, hence
  ///   `paintedEnd <= scrollY`, so they can never match the (strict) hit
  ///   predicate;
  /// - rows past the window have `structuralStart > scrollY + D`, hence
  ///   `paintedStart > scrollY` strictly, any LIVE one matches
  ///   trivially (even at zero extent);
  /// - therefore only the window needs exact per-row testing, and the
  ///   full scan's fallback (highest-index live row) is either the last
  ///   live row seen inside the window (phase 1 tracks it, live rows in
  ///   the window can FAIL the predicate, e.g. the pointer below the
  ///   whole list with the seed clamped to the last row) or, when the
  ///   window and everything after it hold no live row at all, the first
  ///   live row walking down from the seed.
  ({TKey key, double paintedOffset, double extent})? _findRowBoundedScan(
    double scrollY,
    List<TKey> visible,
  ) {
    final orderNids = controller.orderNidsView;
    final n = visible.length;
    final d = controller.composedSlideAbsDeltaBound;
    final upperBound = scrollY + d;
    final seed = _findFirstVisibleIndex(scrollY - d);
    debugLastFindRowIterationCount = 0;
    final liftStart = controller.previewLiftedStartIndex;
    final liftEnd = liftStart < 0
        ? -1
        : liftStart + controller.previewLiftedCount;

    TKey? lastLiveKey;
    double lastLiveOffset = 0.0;
    double lastLiveExtent = 0.0;

    // Phase 1: exact scan inside the window, tracking the last live row
    // (hit or miss) for the fallback.
    int i = seed;
    for (; i < n; i++) {
      final nid = orderNids[i];
      final structural = _nodeOffsetsByNid[nid];
      if (structural > upperBound) {
        // Not counted here: phase 2 examines (and counts) this row.
        break;
      }
      debugLastFindRowIterationCount++;
      final key = visible[i];
      if (controller.isPendingDeletion(key)) {
        continue;
      }
      if (i >= liftStart && i < liftEnd) {
        continue;
      }
      final painted = structural + controller.getSlideDeltaNid(nid);
      final extent = _nodeExtentsByNid[nid];
      if (scrollY < painted + extent) {
        return (key: key, paintedOffset: painted, extent: extent);
      }
      lastLiveKey = key;
      lastLiveOffset = painted;
      lastLiveExtent = extent;
    }

    // Phase 2: the first live row past the window matches trivially
    // (painted start strictly below it can't reach back above scrollY).
    // O(consecutive pending-deletion rows), not O(N).
    for (; i < n; i++) {
      debugLastFindRowIterationCount++;
      final key = visible[i];
      if (controller.isPendingDeletion(key)) {
        continue;
      }
      if (i >= liftStart && i < liftEnd) {
        continue;
      }
      final nid = orderNids[i];
      final painted = _nodeOffsetsByNid[nid] + controller.getSlideDeltaNid(nid);
      return (key: key, paintedOffset: painted, extent: _nodeExtentsByNid[nid]);
    }

    // Phase 3: no live row at/after the seed matched. The highest-index
    // live row at or after the seed was tracked by phase 1; otherwise every
    // live row sits above the window, walk down for the highest one.
    if (lastLiveKey != null) {
      return (
        key: lastLiveKey,
        paintedOffset: lastLiveOffset,
        extent: lastLiveExtent,
      );
    }
    for (int j = seed - 1; j >= 0; j--) {
      debugLastFindRowIterationCount++;
      final key = visible[j];
      if (controller.isPendingDeletion(key)) {
        continue;
      }
      if (j >= liftStart && j < liftEnd) {
        continue;
      }
      final nid = orderNids[j];
      final painted = _nodeOffsetsByNid[nid] + controller.getSlideDeltaNid(nid);
      return (key: key, paintedOffset: painted, extent: _nodeExtentsByNid[nid]);
    }
    return null;
  }

  ({TKey key, double paintedOffset, double extent}) _liveRowAt(
    int visibleIndex,
    TKey key,
  ) {
    final double offset;
    final double extent;
    if (_bulkCumulativesValid) {
      // Per-nid slots aren't kept fresh for out-of-cache-region nids under
      // the bulk fast path; derive from cumulatives.
      offset = _offsetAtVisibleIndex(visibleIndex);
      extent = _offsetAtVisibleIndex(visibleIndex + 1) - offset;
    } else {
      final nid = _controller.nidOf(key);
      offset = _nodeOffsetsByNid[nid];
      extent = _nodeExtentsByNid[nid];
    }
    return (key: key, paintedOffset: offset, extent: extent);
  }

  /// Inserts a child for the specified node.
  void insertChild(RenderBox child, TKey nodeId) {
    // Defensive drop of any prior box at this slot. Normal lifecycle pairs
    // removeRenderObjectChild before insertRenderObjectChild, but a path
    // that skips remove (forgetChild + reparent, an exception between
    // remove/insert) would leave the old box adopted, causing adoptChild
    // to assert "child already has a parent" or the old box to become a
    // zombie still walked by attach/detach.
    final existing = _children[nodeId];
    if (existing != null && !identical(existing, child)) {
      dropChild(existing);
    }
    _children[nodeId] = child;
    adoptChild(child);
    (child.parentData! as SliverTreeParentData).nodeId = nodeId;
  }

  /// Removes the child for the specified node.
  void removeChild(RenderBox child, TKey nodeId) {
    if (identical(_children[nodeId], child)) {
      _children.remove(nodeId);
    }
    dropChild(child);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // RENDER OBJECT LIFECYCLE
  // ══════════════════════════════════════════════════════════════════════════

  @override
  void setupParentData(covariant RenderObject child) {
    if (child.parentData is! SliverTreeParentData) {
      child.parentData = SliverTreeParentData();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    for (final child in _children.values) {
      child.attach(owner);
    }
    _controller.registerRenderHost(this);
  }

  @override
  void detach() {
    _controller.unregisterRenderHost(this);
    // A pending FLIP baseline AND any registered ghosts may carry stale
    // state across the detach/re-attach gap (e.g. ghost entries against
    // freed nids). `_composer.reset()` drops both maps. Practical impact
    // is muted because the next `_consumeSlideBaselineIfAny` would also
    // run `pruneSettled`, but this defense-in-depth catches the race
    // where a structural mutation happens while detached.
    _composer.reset();
    // Phantom-exit ghost records and entry-phantom clips are the same
    // staleness class the composer reset defends against, drop them
    // alongside it.
    _phantomExitGhosts = null;
    _phantomClipAnchors = null;
    _droppedAnchors = null;
    _clipAnchorsMigratedThisLayout = null;
    _consumeStructuralScratch = Float64List(0);
    // Out-of-layout scratch can hold extents against the now-stale
    // controller state; drop it so re-attach materializes fresh.
    _findFirstScratchCumulative = null;
    _findFirstScratchGen = -1;
    _findFirstScratchCount = 0;
    super.detach();
    for (final child in _children.values) {
      child.detach();
    }
  }

  // The extent-debt terms stay across a detach: a GlobalKey move detaches
  // and re-attaches this same render object while the controller's slides
  // run on, and the terms ease the extent beside them. The unmount that
  // ends this host disposes it.
  @override
  void dispose() {
    _controller.clearExtentDebt(this);
    super.dispose();
  }

  /// Filters out children whose nodes have been removed from the controller
  /// (or are mid-exit) so screen readers don't announce/focus them while
  /// the render boxes wait for their exit animation to settle and the
  /// layout after it to evict them.
  ///
  /// Walks in visual order (sticky headers first, then in-flow visible
  /// nodes top-to-bottom) so screen readers announce rows in the same
  /// order the user sees them rather than raw insertion order.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    // Sticky headers paint on top, shallowest first (visual top).
    for (final sticky in _sticky.headers) {
      final child = getChildForNode(sticky.nodeId);
      if (child == null) continue;
      if (controller.getNodeData(sticky.nodeId) == null) continue;
      if (controller.isExiting(sticky.nodeId)) continue;
      visitor(child);
    }
    // Then in-flow visible nodes, skipping any already emitted as sticky.
    // Iterate the MOUNTED set (bounded by the cache region plus retained
    // rows) rather than the full visible order, which would pay an
    // O(N_visible) sweep per semantics pass to visit O(mounted) children.
    // Sort by visible index so screen readers still get top-to-bottom
    // visual order.
    debugLastSemanticsIterationCount = 0;
    final inFlow = <(int, RenderBox)>[];
    for (final entry in _children.entries) {
      debugLastSemanticsIterationCount++;
      final nodeId = entry.key;
      final nid = _controller.nidOf(nodeId);
      if (nid < 0) continue;
      if (_sticky.isSticky(nid)) continue;
      if (controller.getNodeData(nodeId) == null) continue;
      if (controller.isExiting(nodeId)) continue;
      final idx = _controller.visibleIndexOfNid(nid);
      if (idx < 0) continue;
      inFlow.add((idx, entry.value));
    }
    inFlow.sort((a, b) => a.$1.compareTo(b.$1));
    for (final e in inFlow) {
      visitor(e.$2);
    }
  }

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    for (final child in _children.values) {
      visitor(child);
    }
  }

  @override
  void redepthChildren() {
    for (final child in _children.values) {
      redepthChild(child);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // STICKY HEADER COMPUTATION
  // ══════════════════════════════════════════════════════════════════════════
  //
  // Owned by [_sticky] (see [StickyHeaderComputer]). The render object
  // hands off scroll inputs and per-nid offset/extent arrays each layout;
  // paint, hit-test, and transform read [_sticky.headers] /
  // [_sticky.infoForNid] for the per-frame results.

  /// Grow-only scratch buffer for [_buildParentDataRefreshCumulative] so
  /// off-cache refresh frames reuse one allocation instead of allocating
  /// a fresh Float64List(N+1) per frame.
  Float64List _parentDataRefreshScratch = Float64List(0);

  /// Builds the fresh structural cumulative the off-cache parentData
  /// refresh indexes into (prefix sums of current animated extents over
  /// the visible order). O(N_visible); called at most once per layout,
  /// and only on frames where an off-cache, live, visible child is
  /// actually mounted.
  Float64List _buildParentDataRefreshCumulative(int visibleCount) {
    debugLastParentDataCumulativeBuilds++;
    if (_parentDataRefreshScratch.length < visibleCount + 1) {
      _parentDataRefreshScratch = Float64List(
        math.max(
          visibleCount + 1,
          math.max(16, _parentDataRefreshScratch.length * 2),
        ),
      );
    }
    final cum = _parentDataRefreshScratch;
    final orderNids = controller.orderNidsView;
    double acc = 0.0;
    for (int i = 0; i < visibleCount; i++) {
      cum[i] = acc;
      acc += controller.getCurrentExtentNid(orderNids[i]);
    }
    cum[visibleCount] = acc;
    return cum;
  }

  /// Bulk fast-path escape hatch shared by Pass 2's extent-change handler
  /// and the sticky force-create path. Under [_bulkCumulativesValid] the
  /// per-nid extent slots are fresh ONLY for nids admission flagged this
  /// layout, any full-order offset recompute must first materialize the
  /// stale slots (from [fromIndex] onward, skipping the flagged nids) from
  /// the controller's current animated extents, then drop the fast path
  /// for this frame. The next frame rebuilds the cumulatives fresh via
  /// [_rebuildBulkCumulatives].
  ///
  /// The skip asks [_inCacheRegionByNid] per nid rather than testing
  /// membership of `[cacheStartIndex, cacheEndIndex)`. Under a bulk
  /// collapse the two differ: the post view's prefix hop leaves unvisited
  /// members INSIDE that range holding their pre-collapse extents, and a
  /// range-keyed skip would leave them stale and overstate
  /// `geometry.scrollExtent` by the whole collapsed remainder.
  ///
  /// Nodes measured earlier this frame are safe to overwrite:
  /// [_layoutNodeChild] stores measurements through
  /// `controller.setFullExtent`, so `getCurrentExtentNid` already returns
  /// the measured value for them.
  void _materializeBulkStaleExtents({
    required int fromIndex,
    required int visibleCount,
  }) {
    final orderNids = controller.orderNidsView;
    for (int i = fromIndex; i < visibleCount; i++) {
      final nid = orderNids[i];
      if (_inCacheRegionByNid[nid] != 0) continue;
      _nodeExtentsByNid[nid] = controller.getCurrentExtentNid(nid);
    }
    _bulkCumulativesValid = false;
  }

  /// Recomputes [_nodeOffsetsByNid] from current [_nodeExtentsByNid] and
  /// returns the new total scroll extent. Call after Pass 2 when extents
  /// have been updated with actual measured values.
  double _recomputeOffsets() {
    double offset = 0.0;
    final orderNids = _controller.orderNidsView;
    final n = _controller.visibleNodeCount;
    for (int i = 0; i < n; i++) {
      final nid = orderNids[i];
      _nodeOffsetsByNid[nid] = offset;
      offset += _nodeExtentsByNid[nid];
    }
    return offset;
  }

  /// Incremental variant of [_recomputeOffsets] that only walks from
  /// [fromIndex] forward. Offsets for earlier indices are assumed
  /// already correct, extents only affect the offsets of nodes that
  /// come AFTER them, so changes at index `k` leave indices `< k`
  /// untouched. Returns the new total scroll extent.
  double _recomputeOffsetsFrom(int fromIndex) {
    final n = _controller.visibleNodeCount;
    if (n == 0) return 0.0;
    if (fromIndex <= 0) return _recomputeOffsets();

    final orderNids = _controller.orderNidsView;
    double offset = _nodeOffsetsByNid[orderNids[fromIndex]];
    for (int i = fromIndex; i < n; i++) {
      final nid = orderNids[i];
      _nodeOffsetsByNid[nid] = offset;
      offset += _nodeExtentsByNid[nid];
    }
    return offset;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // NODE LAYOUT
  // ══════════════════════════════════════════════════════════════════════════

  /// Lays out a single node's child and updates extent bookkeeping.
  ///
  /// Records the child's height as the node's measured full extent
  /// ([TreeController.setFullExtent]) unless [record] is false, which a
  /// caller passes for a row whose measurement it may hold back and then
  /// records itself if it keeps it. Only a row that is not animating may
  /// pass false: its animated extent is its height whether or not the
  /// height is recorded first.
  ///
  /// Returns the actual animated extent, the child's height, and the
  /// child, or null if the child doesn't exist. Uses a consistent
  /// width-tight, height-flexible constraint shape so rows can change
  /// height at the same width. Flutter's built-in `RenderBox.layout`
  /// short-circuit handles the unchanged case efficiently.
  ({double extent, double height, RenderBox child})? _layoutNodeChild(
    TKey nodeId,
    int nid,
    double crossAxisExtent, {
    bool record = true,
  }) {
    final child = getChildForNode(nodeId);
    if (child == null) return null;

    final indent = controller.getIndentNid(nid);
    final w = math.max(0.0, crossAxisExtent - indent);
    final childConstraints = BoxConstraints(
      minWidth: w,
      maxWidth: w,
      minHeight: 0.0,
      maxHeight: double.infinity,
    );

    // Always call layout: the child's own early-exit handles the case
    // where neither constraints nor needs-layout changed. This ensures
    // internally-dirty children (from setState) still get processed.
    child.layout(childConstraints, parentUsesSize: true);
    final height = child.size.height;
    assert(record || !controller.isAnimatingNid(nid));
    if (record) {
      controller.setFullExtent(nodeId, height);
    }

    final actualAnimatedExtent = controller.getAnimatedExtentNid(nid, height);

    final parentData = child.parentData! as SliverTreeParentData;
    parentData.nodeId = nodeId;
    parentData.indent = indent;
    parentData.visibleExtent = actualAnimatedExtent;

    return (extent: actualAnimatedExtent, height: height, child: child);
  }

  /// [LayoutAdmissionPolicy.admit]'s paint floor, carried past the rows
  /// admission admitted onto the heights the measurement loop has just
  /// taken. Admission places each row by its stored extent, which for a
  /// row never measured is a guess ([TreeController.defaultExtent]); when
  /// the admitted rows measure shorter than that, rows admission placed
  /// below the viewport sit inside it, and no layout would build them
  /// until something else asked for one. From [fromIndex], every row of
  /// which moved by [measuredShift], this builds them through
  /// [LayoutAdmissionPolicy.admitPaintFloorFrom], measuring each before
  /// placing the next, so the floor holds on measured heights: every row
  /// it covers whose span meets the paint region is built, and rows whose
  /// extents animate are passed over as admission passes them.
  ///
  /// Each row is admitted as admission admits one, flag and sparse track,
  /// with its offset and measured extent slots written, so the offset
  /// recompute and the parentData rewrite after the measurement loop cover
  /// these rows too. Visits every row from [fromIndex] that starts before
  /// [paintRegionEnd]; it runs only on a layout whose measurements changed
  /// an extent. Returns the total change in extent its measurements made,
  /// for the caller's scroll extent, and adds to [remeasured], when given,
  /// each change it made to a row whose stored extent was a measurement;
  /// no scroll correction absorbs these, since every row it measures lies
  /// below the admitted ones.
  double _admitRowsMeasurementBroughtOnScreen({
    required int fromIndex,
    required double measuredShift,
    required double paintRegionStart,
    required double paintRegionEnd,
    required double crossAxisExtent,
    required List<_Remeasured>? remeasured,
  }) {
    double extentDelta = 0.0;
    _admission.admitPaintFloorFrom(
      fromIndex: fromIndex,
      paintRegionStart: paintRegionStart,
      paintRegionEnd: paintRegionEnd,
      // Pre-measurement geometry on both arms: the bulk cumulatives are
      // still the authority until the extent-change handler drops them.
      topOf: _structuralOffsetAt,
      // The chain Pass 1 places rows by; on the bulk arm a row's own slot
      // is not written.
      extentOf: controller.getCurrentExtentNid,
      topShift: measuredShift,
      admitRow: (int nid, int visibleIndex, double top) {
        final storedExtent = controller.getCurrentExtentNid(nid);
        final nodeId = controller.keyOfNid(nid);
        if (nodeId == null) {
          return storedExtent;
        }
        _inCacheRegionByNid[nid] = 1;
        _writeCacheRegionNid(nid);
        invokeLayoutCallback<SliverConstraints>((SliverConstraints _) {
          childManager?.createChild(nodeId);
        });
        final wasMeasured =
            remeasured != null && controller.getMeasuredExtentNid(nid) != null;
        final measured = _layoutNodeChild(nodeId, nid, crossAxisExtent);
        final extent = measured?.extent ?? storedExtent;
        _nodeOffsetsByNid[nid] = top;
        _nodeExtentsByNid[nid] = extent;
        extentDelta += extent - storedExtent;
        if (remeasured != null && wasMeasured && extent != storedExtent) {
          remeasured.add((nid: nid, change: extent - storedExtent));
        }
        return extent;
      },
    );
    return extentDelta;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LAYOUT
  // ══════════════════════════════════════════════════════════════════════════

  @override
  void performLayout() {
    debugPerformLayoutCount++;
    debugLastParentDataRefreshIterationCount = 0;
    _debugPaintedBottomVisits = 0;
    debugLastParentDataCumulativeBuilds = 0;
    debugStickyOffsetAuthorityMismatchCount = 0;
    final constraints = this.constraints;
    // This sliver's layout and paint code assume a vertical-forward axis.
    // Child constraints, offset math, sticky pinning and hit-testing all use
    // plain (x = indent, y = layoutOffset) coordinates with no axis mapping.
    // Running in any other axis/growth/reverse configuration silently renders
    // incorrectly, so fail loudly in debug builds.
    final bool axisOk =
        constraints.axis == Axis.vertical &&
        constraints.axisDirection == AxisDirection.down &&
        constraints.growthDirection == GrowthDirection.forward;
    if (!axisOk) {
      // Release-safe degraded behavior: report zero geometry rather than
      // miscompute against vertical-down assumptions. Mirrors the empty-tree
      // pattern just below: didStartLayout before setting geometry,
      // didFinishLayout after.
      //
      // The fallback runs BEFORE the assert so that even in debug builds
      // (where the assert throws and the framework catches it) downstream
      // layout/semantics/paint see valid zero geometry instead of a null
      // SliverGeometry. Without this ordering, the framework cascades to
      // multiple downstream null-check errors trying to walk an unlaid sliver.
      childManager?.didStartLayout();
      geometry = SliverGeometry.zero;
      childManager?.didFinishLayout();
    }
    assert(
      axisOk,
      "SliverTree currently supports only vertical, forward-growing axes "
      "(Axis.vertical, AxisDirection.down, GrowthDirection.forward). Got "
      "axis=${constraints.axis}, axisDirection=${constraints.axisDirection}, "
      "growthDirection=${constraints.growthDirection}.",
    );
    if (!axisOk) return;
    childManager?.didStartLayout();

    final visibleNodes = controller.visibleNodes;
    if (visibleNodes.isEmpty) {
      // An animated mutation may have staged a FLIP baseline and then
      // emptied the tree in the same frame. Discard it here, under
      // first-wins staging a stranded baseline would block every later
      // beginSlideBaseline, and when the tree repopulates the stale
      // pre-empty offsets would be consumed as the FLIP "before" of an
      // unrelated mutation (wrong one-frame deltas). Ghost/phantom
      // state is likewise keyed against rows that no longer exist,
      // mirror the controller-swap reset. Scroll bookkeeping restarts
      // fresh with the repopulated tree.
      _composer.reset();
      _phantomExitGhosts = null;
      _phantomClipAnchors = null;
      _droppedAnchors = null;
      _clipAnchorsMigratedThisLayout = null;
      // The rows that repopulate the tree joined no batch of a term.
      controller.clearExtentDebt(this);
      _lastObservedScrollOffset = double.nan;
      _structureChanged = true;
      _lastVisibleNodeCount = 0;
      // Nothing was admitted, so no bound was honored either; leaving a
      // stale one would let a later tick read "already admitted" for a
      // window this layout never opened.
      _admittedSlideBound = 0.0;
      geometry = SliverGeometry.zero;
      _evictUnretainedChildren();
      childManager?.didFinishLayout();
      return;
    }

    // Step 0a: Prune freed/settled entries from `_phantomExitGhosts`
    // every layout. Runs unconditionally (not just when slides are idle)
    // so dead entries don't accumulate during active slide cycles. Paint
    // passes below can iterate these maps read-only because of this prune.
    _pruneSettledPhantomExitGhosts();
    _pruneDroppedAnchors();

    // Step 0b: Same for the composer ghost registry. `pruneSettled`
    // handles both freed-key (nid < 0) and settled (both deltas == 0)
    // entries. When all FLIP slides have settled, we additionally drop
    // everything via `clearAll` so the map shrinks back to empty.
    //
    // Both branches are FLIP-only. A held make-room preview keeps the
    // composed `hasActiveSlides` true for a whole drag, so gating on it
    // sent every layout down the prune branch, where the composed
    // criterion then retained any ghost the preview had shifted.
    if (_composer.hasGhosts) {
      if (!controller.hasActiveFlipSlides) {
        _composer.ghosts.clearAll();
      } else {
        _composer.ghosts.pruneSettled();
      }
    }

    _ensureLayoutCapacity();

    // Detect structure changes
    if (controller.structureGeneration != _lastStructureGeneration) {
      _structureChanged = true;
      _sticky.dirty = true;
      _lastStructureGeneration = controller.structureGeneration;
    }
    if (visibleNodes.length != _lastVisibleNodeCount) {
      _structureChanged = true;
      _sticky.dirty = true;
    }

    final scrollOffset = constraints.scrollOffset;
    final remainingPaintExtent = constraints.remainingPaintExtent;
    final remainingCacheExtent = constraints.remainingCacheExtent;
    final crossAxisExtent = constraints.crossAxisExtent;

    // Cache region bounds: per sliver protocol, remainingCacheExtent starts
    // at scrollOffset + cacheOrigin (cacheOrigin is typically <= 0).
    final cacheOrigin = constraints.cacheOrigin;
    final cacheStart = scrollOffset + cacheOrigin;
    final cacheEnd = cacheStart + remainingCacheExtent;

    // Slide-pipeline ordering:
    //
    //   1. Build the current viewport snapshot.
    //   2. If scroll changed since last layout, edge ghosts exist and no
    //      mutation baseline is pending, normalize the ghost map for the
    //      current viewport: re-promotions and direction flips install
    //      their slides at once. A re-promotion aims at the last layout's
    //      offsets, and `_reaimEdgeSlidesOnMeasurement` re-aims it on this
    //      layout's measurements. With a pending baseline the consume's
    //      `reEvaluateGhostStatus` makes the same decisions inside its
    //      batch, against the baseline it has moved into this frame, so
    //      the ghost map must still hold the edges that baseline was
    //      staged against.
    //   3. Consume the pending mutation baseline.
    //   4. Update `_lastObservedScrollOffset` to the new scroll.
    //
    // `snapshotVisibleOffsets()` walks `visibleNodes` with
    // `getCurrentExtent`, which is independent of Pass 1's per-nid
    // offset array, so all three steps are safe before Pass 1.
    final currentViewport = _currentViewportSnapshot();
    final currentScroll = currentViewport.scrollOffset;
    final scrollChanged =
        !_lastObservedScrollOffset.isNaN &&
        currentScroll != _lastObservedScrollOffset;
    List<EdgeSlideAim<TKey>>? scrollPromoted;
    if (scrollChanged && _composer.hasGhosts && !_composer.isBaselineStaged) {
      _composer.ghosts.normalizeForViewport(
        viewport: currentViewport,
        promotedOut: scrollPromoted = <EdgeSlideAim<TKey>>[],
      );
    }
    final consumeFinish = _consumeSlideBaselineIfAny(
      currentViewport: currentViewport,
    );
    final List<_Remeasured>? remeasured = consumeFinish == null
        ? null
        : <_Remeasured>[];
    _lastObservedScrollOffset = currentScroll;

    // FLIP-slide overreach (Option A): during a slide, a row's painted y
    // can differ from its structural y by up to `slideOverreach` px in
    // either direction. Widen the effective cache region by that amount
    // so rows whose painted y lies in the viewport, but whose structural
    // y is outside the normal cache region, still get built. Without
    // this, a swap of two large subtrees leaves a visible gap at the slot
    // where a sliding row should appear (no child created for it), and
    // the gap does NOT resolve on scroll because the build decision still
    // only considers structural offsets. Overreach shrinks to 0 as the
    // slide progresses (see [TreeController.composedSlideAbsDeltaBound]),
    // so the transient overbuild contracts with the animation.
    //
    // Future optimization (Option B): replace this blanket clamp with a
    // per-entry precise union. For each active slide, compute the
    // structural index range whose painted y (structural + slide delta)
    // intersects the cache region, then union those ranges with the
    // normal cache-region index range. This eliminates the transient
    // overbuild for the common case of a few small slides, at the cost
    // of a per-entry scan every frame. Worth doing only when the
    // overbuild measurably hurts, large-subtree swaps are rare and
    // short-lived, so the blanket clamp is usually fine.
    // Summed bound, not max: a row can carry a FLIP delta AND a held
    // make-room offset at once (drag started mid-FLIP), and the composed
    // displacement reaches the sum. Identical to the max whenever only
    // one engine is active.
    final slideOverreach = controller.composedSlideAbsDeltaBound;
    _admittedSlideBound = slideOverreach;
    final effectiveCacheStart = cacheStart - slideOverreach;
    final effectiveCacheEnd = cacheEnd + slideOverreach;

    // ────────────────────────────────────────────────────────────────────────
    // PASS 1: Calculate offsets and extents
    // ────────────────────────────────────────────────────────────────────────
    double totalScrollExtent;
    final bool hasAnimations = controller.hasActiveAnimations;
    // Fetch the bulk-animation snapshot once so downstream branches share a
    // single read of value/generation/membership. Per-key membership
    // queries inside _rebuildBulkCumulatives go through this snapshot too.
    final BulkAnimationData<TKey> bulkData = controller.bulkAnimationData();
    final bool bulkOnly = bulkData.isValid && !controller.hasOpGroupAnimations;

    if (bulkOnly) {
      // Fast path: bulk animation only. Every node's offset is a scalar
      // function of position via the precomputed cumulatives. Avoid touching
      // _nodeOffsetsByNid for nodes outside the cache region, that write
      // is what the per-frame O(N) cost was buying.
      final bulkGen = bulkData.generation;
      final estimateGen = controller.estimatedExtentGeneration;
      final n = visibleNodes.length;
      if (!_bulkCumulativesValid ||
          _bulkCumulativesCount != n ||
          bulkGen != _lastBulkAnimationGeneration ||
          estimateGen != _lastBulkEstimateGeneration ||
          _structureChanged) {
        _rebuildBulkCumulatives(visibleNodes, bulkData);
        _lastBulkAnimationGeneration = bulkGen;
        _lastBulkEstimateGeneration = estimateGen;
        _structureChanged = false;
      }
      _bulkValueCached = bulkData.value;
      totalScrollExtent = _offsetAtVisibleIndex(n);
      _lastFrameUsedBulkCumulatives = true;
    } else if (_structureChanged || _lastFrameUsedBulkCumulatives) {
      // Either the visible order changed OR we just exited the bulk-only
      // fast path, in both cases the per-nid offset/extent arrays are
      // not guaranteed fresh for every visible node, so do a full walk.
      _bulkCumulativesValid = false;
      _lastFrameUsedBulkCumulatives = false;
      totalScrollExtent = 0.0;

      final orderNids = controller.orderNidsView;
      final n = visibleNodes.length;
      for (int i = 0; i < n; i++) {
        final nid = orderNids[i];
        _nodeOffsetsByNid[nid] = totalScrollExtent;
        final extent = controller.getCurrentExtentNid(nid);
        _nodeExtentsByNid[nid] = extent;
        totalScrollExtent += extent;
      }

      _structureChanged = false;
    } else if (!hasAnimations && !_animationsWereActive) {
      // Pure scrolling: no animations active now or last frame.
      // Offsets and extents are unchanged, reuse cached total.
      totalScrollExtent = _lastTotalScrollExtent;
    } else if (hasAnimations) {
      // Active animation frame: only indices at or beyond the first
      // animating node can have changed offsets/extents. Everything
      // before them has stable cached values from the prior frame.
      final firstAnimIdx = controller.computeFirstAnimatingVisibleIndex();
      if (firstAnimIdx >= visibleNodes.length) {
        // Animating nodes exist but none are in the visible order
        // (e.g. an animation on a subtree that was moved out of view).
        // Nothing to recompute here.
        totalScrollExtent = _lastTotalScrollExtent;
      } else {
        final orderNids = controller.orderNidsView;
        if (firstAnimIdx == 0) {
          totalScrollExtent = 0.0;
        } else {
          final prevNid = orderNids[firstAnimIdx - 1];
          totalScrollExtent =
              _nodeOffsetsByNid[prevNid] + _nodeExtentsByNid[prevNid];
        }
        for (int i = firstAnimIdx; i < visibleNodes.length; i++) {
          final nid = orderNids[i];
          final newExtent = controller.getCurrentExtentNid(nid);
          _nodeOffsetsByNid[nid] = totalScrollExtent;
          _nodeExtentsByNid[nid] = newExtent;
          totalScrollExtent += newExtent;
        }
      }
    } else {
      // Transitional frame: no active animations this frame, but there
      // were last frame. Some just-settled nodes may have their cached
      // extent stuck at an intermediate interpolated value if the
      // settling frame fired before our last layout. Walk the list with
      // the extent-equality short-circuit so stable-prefix nodes stay
      // cheap and only changed nodes get rewritten.
      totalScrollExtent = 0.0;
      bool foundAnimating = false;

      final orderNids = controller.orderNidsView;
      for (int i = 0; i < visibleNodes.length; i++) {
        final nid = orderNids[i];
        final newExtent = controller.getCurrentExtentNid(nid);
        final oldExtent = _nodeExtentsByNid[nid];

        if (!foundAnimating && oldExtent == newExtent) {
          // Structure is stable in this branch, so the prior-layout slot
          // value is valid; no null-vs-zero ambiguity to guard against.
          totalScrollExtent = _nodeOffsetsByNid[nid] + newExtent;
        } else {
          foundAnimating = true;
          _nodeOffsetsByNid[nid] = totalScrollExtent;
          _nodeExtentsByNid[nid] = newExtent;
          totalScrollExtent += newExtent;
        }
      }
    }

    // Pass 1 is done: does `_nodeOffsetsByNid` now describe EVERY visible
    // row, off-cache ones included? Each non-bulk branch above writes the
    // full visible prefix, so yes; the bulk fast path maintains only the
    // cache region, so no. That includes a bulk frame which LEAVES the
    // fast path later in this method: Pass 2's fall-off rewrites just the
    // tail from the first changed row, so earlier off-cache slots still
    // hold the previous non-bulk frame's values.
    //
    // Frame-local by construction: written here, refined by the sticky
    // block's full recompute below, and read by the parentData refresh,
    // all within this one `performLayout`. Nothing carries it across
    // frames, so there is no stale value to reset anywhere.
    bool offsetsAuthoritative = !bulkOnly;

    // ────────────────────────────────────────────────────────────────────────
    // PASS 2: Create children for nodes in cache region
    // ────────────────────────────────────────────────────────────────────────

    // Clear prior-layout cache-region flags in one memset-style pass.
    // Admission then flags this frame's members one at a time as it admits
    // them; there is no slice of members to mark, the admitted set is
    // sparse inside [cacheStartIndex, cacheEndIndex).
    // Sparse clear of last frame's writes. Iterate the nids we wrote
    // last frame instead of memset'ing the whole nid-indexed array, the
    // array's length tracks nidCapacity, which grows monotonically and
    // dwarfs the actual cache-region size on a long-lived tree.
    for (int i = 0; i < _writtenCacheRegionNidsLen; i++) {
      final nid = _writtenCacheRegionNids[i];
      if (nid < _inCacheRegionByNid.length) {
        _inCacheRegionByNid[nid] = 0;
      }
    }
    _writtenCacheRegionNidsLen = 0;
    final cacheStartIndex = _findFirstVisibleIndex(effectiveCacheStart);

    // Dispatch the per-iteration `if (_bulkCumulativesValid)` branch out of
    // the loop body, it's invariant across one loop run, so a single
    // up-front decision replaces N per-iteration branches. Here it picks
    // the admit CALLBACK and, on the bulk arm, builds the
    // [BulkAdmissionView]; the rule itself is ONE implementation serving
    // both arms, in [LayoutAdmissionPolicy.admit].
    //
    // Bulk arm: scalar offset = _stableCumulative[i] + value *
    // _bulkFullCumulative[i]. Only the DECISION moved. The per-nid slot
    // writes stay here, in the callback, because this object owns those
    // arrays and owns the extent arithmetic that has to stay bitwise equal
    // to the Pass 2 measurement.
    //
    // Both arms: dual-view (live/post) admission cap that pre-mounts
    // post-animation visible rows during a collapse and caps mass-mounting
    // during an expand, under a paint-region floor that admits any
    // non-animating row the viewport paints whatever the two views say.
    // Lives in [LayoutAdmissionPolicy.admit].
    final BulkAdmissionView<TKey>? bulkView;
    final void Function(int nid, int visibleIndex) onAdmit;
    if (_bulkCumulativesValid) {
      bulkView = BulkAdmissionView<TKey>(
        stableCumulative: _stableCumulative,
        fullCumulative: _bulkFullCumulative,
        value: _bulkValueCached,
        isCollapsing: bulkData.isCollapsing,
        bulkData: bulkData,
        hasZeroExtentNonMember: _bulkHasZeroExtentNonMember,
      );
      // Same field `bulkView.value` carries and `_offsetAtVisibleIndex`
      // reads, assigned once per frame from `bulkData.value`, so the slot
      // and the admission decision cannot disagree about `v`.
      final double v = _bulkValueCached;
      onAdmit = (int nid, int visibleIndex) {
        // Moved verbatim from the deleted `_admitBulkFastPath`, carrying
        // M6's extent arithmetic rather than the cumulative difference.
        // Bitwise-identical to the Pass 2 measurement
        // (`AnimationCoordinator.getAnimatedExtent`, which returns
        // `fullExtent * bulk.group.value` for a member and `fullExtent`
        // otherwise), which is what keeps the exact `!=` in the
        // measurement loop firing only on a real height change.
        _nodeOffsetsByNid[nid] = _offsetAtVisibleIndex(visibleIndex);
        final full = controller.getEstimatedExtentNid(nid);
        _nodeExtentsByNid[nid] = bulkData.containsMemberNid(nid)
            ? full * v
            : full;
        _writeCacheRegionNid(nid);
      };
    } else {
      bulkView = null;
      onAdmit = _admitNonBulk;
    }
    debugLastLayoutUsedBulkAdmission = bulkView != null;
    // The returned `cacheEndIndex` is an iteration bound, never a
    // membership test: freshness is [_inCacheRegionByNid] per nid and
    // enumeration is [_writtenCacheRegionNids]. Its one reader is
    // [_admitRowsMeasurementBroughtOnScreen], which resumes the paint
    // floor where admission stopped.
    final cacheEndIndex = _admission.admit(
      cacheStartIndex: cacheStartIndex,
      visibleNodes: visibleNodes,
      nodeOffsetsByNid: _nodeOffsetsByNid,
      nodeExtentsByNid: _nodeExtentsByNid,
      inCacheRegionByNid: _inCacheRegionByNid,
      onCacheRegionAdmit: onAdmit,
      effectiveCacheStart: effectiveCacheStart,
      effectiveCacheEnd: effectiveCacheEnd,
      paintRegionStart: scrollOffset,
      paintRegionEnd: scrollOffset + remainingPaintExtent,
      slideOverreach: slideOverreach,
      remainingCacheExtent: remainingCacheExtent,
      bulkView: bulkView,
    );

    // Create children for the rows admission actually admitted.
    //
    // Iterate the sparse track, not `[cacheStartIndex, cacheEndIndex)`.
    // That range is an iteration bound and contains rows that were iterated
    // but not admitted (off-screen exits during a collapse, iterated past
    // to reach the post-animation-visible following rows; and under a bulk
    // collapse the entire hopped-over span), which must not be built. The
    // track holds admitted nids only, in ascending visible-index order, so
    // no per-row gate is needed and no TKey hash is paid to reach the nid.
    if (_writtenCacheRegionNidsLen > 0) {
      invokeLayoutCallback<SliverConstraints>((SliverConstraints constraints) {
        for (int pos = 0; pos < _writtenCacheRegionNidsLen; pos++) {
          final nodeId = controller.keyOfNid(_writtenCacheRegionNids[pos]);
          if (nodeId == null) continue;
          childManager?.createChild(nodeId);
        }
      });
    }

    // Layout the children: track whether any extent changed to skip
    // the O(N) _recomputeOffsets when sizes are stable (cache hit path).
    // Also track the smallest index whose extent changed so we can walk
    // only from there when recomputing offsets, and the POSITION of that
    // row in the sparse track, so the parentData rewrite below resumes the
    // track without a second search.
    bool extentsChanged = false;
    int firstChangedIdx = visibleNodes.length;
    double aboveAnchorDelta = 0.0;
    final double scrollExtentBeforeMeasurement = totalScrollExtent;

    // H1: a row entirely above the viewport top that measures to a new
    // extent shifts everything below it, and the layout emits a
    // scrollOffsetCorrection that moves `pixels` with the content. Decided
    // before measuring, because a measurement the layout cannot correct
    // must not be recorded: its rows stay at their stored extents, owed to
    // a later layout that can, and the content does not move.
    //
    // `correctionsAllowed` is a RE-ENTRANCY gate, not a displacement
    // gate: the emit aborts this method and the viewport re-runs it at a
    // different scrollOffset, which must not replay the once-per-frame
    // pre-Pass-1 slide pipeline (ghost normalization fires on
    // scrollChanged; the baseline slot is CONSUME-ONCE and its slides
    // bind to this frame's viewport, so the re-run would get null and
    // could redo none of it). FLIP-only for the family's usual reason
    // asked of a re-entrancy question: a held preview never goes idle,
    // and the composed flag would refuse every correction for the whole
    // of a drag, precisely when the offset array is read against
    // `pixels` on every pointer event (the accumulator itself reads only
    // STRUCTURAL offsets, so displacement is not the issue). Carve-out
    // inventory category (e), SCROLL-CORRECTION RE-ENTRANCY. Read here,
    // after the slide pipeline has run, so the measurements and the emit
    // see one answer.
    final bool correctionsAllowed =
        !controller.hasActiveFlipSlides && !_composer.hasGhosts;
    final bool canCorrectScroll =
        correctionsAllowed && _correctionsThisFrame < _kMaxCorrectionsPerFrame;
    bool measurementHeldBack = false;
    int firstChangedTrackPos = _writtenCacheRegionNidsLen; // none yet

    for (int pos = 0; pos < _writtenCacheRegionNidsLen; pos++) {
      final nid = _writtenCacheRegionNids[pos];
      final nodeId = controller.keyOfNid(nid);
      if (nodeId == null) continue;
      final estimatedExtent = _nodeExtentsByNid[nid];
      // The offset compare IS "this row lies entirely above the anchor
      // row", the same comparison `_findFirstVisibleIndex` binary-searches,
      // evaluated on pre-measurement geometry: this loop writes no
      // offsets. Animating rows are excluded: their movement is the
      // animation's, already accounted for by Pass 1, not a measurement
      // residual.
      final bool aboveAnchor =
          _nodeOffsetsByNid[nid] + estimatedExtent <= scrollOffset &&
          !controller.isAnimatingNid(nid);
      final bool mayHoldBack = aboveAnchor && !canCorrectScroll;
      final bool wasMeasured =
          remeasured != null && controller.getMeasuredExtentNid(nid) != null;
      final measured = _layoutNodeChild(
        nodeId,
        nid,
        crossAxisExtent,
        record: !mayHoldBack,
      );
      if (measured == null) continue;
      final actualAnimatedExtent = measured.extent;

      if (mayHoldBack) {
        if (actualAnimatedExtent != estimatedExtent) {
          // Owed to a layout that can correct it. The row keeps the
          // stored extent the offsets below were built from, and paints
          // clipped to it, so a child taller than that slot cannot reach
          // into the viewport.
          measurementHeldBack = true;
          final parentData =
              measured.child.parentData! as SliverTreeParentData;
          parentData.layoutOffset = _nodeOffsetsByNid[nid];
          parentData.visibleExtent = estimatedExtent;
          continue;
        }
        controller.setFullExtent(nodeId, measured.height);
      }
      if (actualAnimatedExtent != estimatedExtent) {
        _nodeExtentsByNid[nid] = actualAnimatedExtent;
        totalScrollExtent += actualAnimatedExtent - estimatedExtent;
        if (aboveAnchor) {
          aboveAnchorDelta += actualAnimatedExtent - estimatedExtent;
        } else if (remeasured != null && wasMeasured) {
          remeasured.add((
            nid: nid,
            change: actualAnimatedExtent - estimatedExtent,
          ));
        }
        if (!extentsChanged) {
          extentsChanged = true;
          firstChangedTrackPos = pos;
          // Once per layout: the track ascends in visible index, so the
          // first tracked entry whose extent changed is also the
          // lowest-index changed row.
          firstChangedIdx = controller.visibleIndexOfNid(nid);
        }
      }

      final parentData = measured.child.parentData! as SliverTreeParentData;
      parentData.layoutOffset = _nodeOffsetsByNid[nid];
    }

    // Admission decided from stored extents, guesses for rows never
    // measured; when the measurements just taken changed them, rows it
    // placed below the viewport may now sit inside it. Every admitted row
    // precedes `cacheEndIndex`, so every row from there on moved by the
    // whole measured change.
    if (extentsChanged && cacheEndIndex < visibleNodes.length) {
      totalScrollExtent += _admitRowsMeasurementBroughtOnScreen(
        fromIndex: cacheEndIndex,
        measuredShift: totalScrollExtent - scrollExtentBeforeMeasurement,
        paintRegionStart: scrollOffset,
        paintRegionEnd: scrollOffset + remainingPaintExtent,
        crossAxisExtent: crossAxisExtent,
        remeasured: remeasured,
      );
    }

    // Only recompute offsets if actual extents differed from estimates.
    // During steady-state animation (constraint cache hit means same sizes),
    // this skips the full O(N) recomputation. When extents did change,
    // only walk from the first changed index forward, offsets before
    // that point are unaffected by later-index extent changes.
    if (extentsChanged) {
      _sticky.dirty = true;

      if (_bulkCumulativesValid) {
        // A child's measured size perturbed _fullExtents mid-bulk; the
        // cumulatives are now inconsistent with truth for positions beyond
        // firstChangedIdx. Materialize per-nid extents for the affected
        // tail so _recomputeOffsetsFrom can walk it, then fall back off
        // the fast path for this frame.
        _materializeBulkStaleExtents(
          fromIndex: firstChangedIdx,
          visibleCount: visibleNodes.length,
        );
      }

      totalScrollExtent = _recomputeOffsetsFrom(firstChangedIdx);

      // Only rewrite parentData.layoutOffset for admitted rows at or after
      // the first one whose extent changed. Earlier admitted rows already
      // had the correct value written in the measurement loop above.
      // Resuming the sparse track at `firstChangedTrackPos` is the sparse
      // equivalent of `max(cacheStartIndex, firstChangedIdx)`: every
      // tracked nid sits at a visible index >= cacheStartIndex by
      // construction, and the track ascends in that index. Rows inside the
      // range that were iterated but NOT admitted are deliberately not
      // rewritten here; the post-sticky parentData refresh owns them.
      for (int pos = firstChangedTrackPos;
          pos < _writtenCacheRegionNidsLen;
          pos++) {
        final nid = _writtenCacheRegionNids[pos];
        final nodeId = controller.keyOfNid(nid);
        if (nodeId == null) continue;
        final child = getChildForNode(nodeId);
        if (child == null) continue;
        final parentData = child.parentData! as SliverTreeParentData;
        parentData.layoutOffset = _nodeOffsetsByNid[nid];
      }
    }

    // Precompute subtree bottoms BEFORE sticky identification so that
    // candidate probing can use O(1) lookups instead of O(n)-per-candidate
    // subtree scans. Skip during animation: candidate probing bails on
    // animating nodes anyway, so the O(3N) precomputation is wasted. The
    // fallback per-candidate scan inside the computer is trivially cheap
    // since it also bails immediately. Also skip when nothing changed
    // since last precomputation (pure scrolling).
    if (_animationsWereActive && !hasAnimations) {
      _sticky.dirty = true; // animation just settled, one final pass
    }
    if (_maxStickyDepth > 0 && !hasAnimations && _sticky.dirty) {
      _sticky.precomputeStableSubtreeBottoms(
        visibleNodes: visibleNodes,
        nodeOffsetsByNid: _nodeOffsetsByNid,
        nodeExtentsByNid: _nodeExtentsByNid,
      );
      _sticky.dirty = false;
    } else if (hasAnimations || _maxStickyDepth == 0) {
      _sticky.invalidatePrecompute();
    }

    // Sticky headers are recomputed on EVERY layout, deliberately with no
    // throttle. Skipping frames during a structural animation would serve a
    // WRONG band rather than an approximate one: every row's extent moves
    // each frame, so `pinnedY` and the candidate probe's answer move with
    // it. (`_forEachStickyCandidate` does not bail on animating candidates
    // either, for the same reason.)
    //
    // The probe merge below is what pays for that: this block runs the
    // candidate walk once per computed layout, repeating it only when it
    // force-creates a row.
    //
    // Compute the sticky set and learn the candidates in one walk.
    //
    // `freshOffsetAt`: under the bulk-only fast path the per-nid arrays
    // are refreshed only for cache-region nids, but the pinned
    // candidate's header row sits ABOVE the viewport, outside the cache
    // region, so its slots hold pre-bulk values while its true offsets
    // move every frame (content before it growing or shrinking). The
    // probe's candidate SELECTION already reads the live bulk cumulatives
    // through `_findFirstVisibleIndex`; hand it the same authority for
    // its geometry (naturalY, the subtree bottom feeding pushUpY), or the
    // two disagree and the band blanks or mispositions for the whole
    // bulk animation. Mirrors `_structuralOffsetAt`'s gate.
    final stickyCandidates = _sticky.computeStickyHeaders(
      scrollOffset: scrollOffset,
      overlap: constraints.overlap,
      visibleNodes: visibleNodes,
      nodeOffsetsByNid: _nodeOffsetsByNid,
      nodeExtentsByNid: _nodeExtentsByNid,
      findFirstVisibleIndex: _findFirstVisibleIndex,
      // Guarded so a maxStickyDepth == 0 tree never pays the getter's
      // fall-off-frame cumulative build for a probe that returns
      // immediately.
      freshOffsetAt: _maxStickyDepth > 0 ? _stickyFreshOffsetAt : null,
    );

    // Force-create and layout any sticky nodes not already in cache region.
    // Filter by the cache-region flag rather than allocating a diff set.
    final newStickyNodes = <TKey>{};
    for (final id in stickyCandidates) {
      final nid = _controller.nidOf(id);
      if (nid < 0 || _inCacheRegionByNid[nid] == 0) {
        newStickyNodes.add(id);
      }
    }
    // True when the sticky block below measured a force-created row at a
    // different extent than its stored estimate and ran the full
    // `_recomputeOffsets`. The parentData refresh loop keys off this: the
    // measurement loop wrote cache-region parentData BEFORE that recompute,
    // so on these frames the cache-region skip premise is void and every
    // mounted child must be re-based on the recomputed offsets, or in-flow
    // rows paint one frame at pre-measure offsets while the sticky band
    // (served by the post-measure re-probe) sits at post-measure ones. The
    // visible symptom was a bare strip between an entering pinned header's
    // band bottom and the first in-flow row below it, exactly on its first
    // pinned frame (see `sticky_entering_root_handover_test.dart`).
    bool stickyMeasurementMovedOffsets = false;
    bool stickyExtentsChanged = false;
    if (newStickyNodes.isNotEmpty) {
      invokeLayoutCallback<SliverConstraints>((
        SliverConstraints constraints,
      ) {
        for (final nodeId in newStickyNodes) {
          childManager?.createChild(nodeId);
        }
      });
      // Track whether any measured sticky extent actually differs from the
      // prior stored (estimated) extent. When all match, Pass 1's offsets
      // and subtree-bottom precompute are still valid, so both the O(N)
      // offset recompute and the O(3N) subtree-bottom precompute can be
      // skipped entirely.
      for (final nodeId in newStickyNodes) {
        final nid = _controller.nidOf(nodeId);
        // Prior estimate read through the SAME chain the measurement
        // resolves: `_layoutNodeChild` returns `getAnimatedExtent(nodeId,
        // child.size.height)`. `_nodeExtentsByNid[nid]` is not that value
        // for an off-cache ANIMATING nid on a bulk frame; these nids were
        // selected precisely because `_inCacheRegionByNid[nid] == 0`, and
        // the bulk admission's `onAdmit` callback writes extent slots only
        // for the nids it admits (the deleted `_admitBulkFastPath` wrote
        // them only from `cacheStartIndex` to its break), so a pinned bulk
        // member holds a previous frame's product (or a never-written 0.0)
        // and the exact `!=` below fires on nothing.
        final priorExtent = controller.getCurrentExtentNid(nid);
        // H1: the same residual class as the measurement loop, held back
        // under the same rule. Position test through the structural
        // authority: these nids are off-cache by construction, so their
        // raw offset slots are stale on a bulk frame (M7's rule). The
        // compare is a guard, not a formality: no sticky gate asserts the
        // candidate's BOTTOM is above `scrollOffset`.
        final visIdx = _controller.visibleIndexOfNid(nid);
        final bool aboveAnchor =
            visIdx >= 0 &&
            _structuralOffsetAt(visIdx, nid) + priorExtent <= scrollOffset &&
            !controller.isAnimatingNid(nid);
        final bool mayHoldBack = aboveAnchor && !canCorrectScroll;
        final bool wasMeasured =
            remeasured != null && controller.getMeasuredExtentNid(nid) != null;
        final measured = _layoutNodeChild(
          nodeId,
          nid,
          crossAxisExtent,
          record: !mayHoldBack,
        );
        if (measured != null) {
          final extent = measured.extent;
          if (mayHoldBack && extent != priorExtent) {
            measurementHeldBack = true;
            _nodeExtentsByNid[nid] = priorExtent;
            final parentData =
                measured.child.parentData! as SliverTreeParentData;
            parentData.visibleExtent = priorExtent;
            continue;
          }
          if (mayHoldBack) {
            controller.setFullExtent(nodeId, measured.height);
          }
          _nodeExtentsByNid[nid] = extent;
          if (extent != priorExtent) {
            stickyExtentsChanged = true;
            if (aboveAnchor) {
              aboveAnchorDelta += extent - priorExtent;
            } else if (remeasured != null && wasMeasured) {
              remeasured.add((nid: nid, change: extent - priorExtent));
            }
          }
        }
      }
      if (stickyExtentsChanged) {
        if (_bulkCumulativesValid) {
          // Mirror Pass 2's extent-change handler: the full recompute
          // below walks EVERY visible nid, but under the bulk fast path
          // only cache-region slots are fresh, materialize the rest
          // first or the recompute overwrites correct offsets and this
          // frame's geometry.scrollExtent with stale-extent garbage.
          _materializeBulkStaleExtents(
            fromIndex: 0,
            visibleCount: visibleNodes.length,
          );
        }
        totalScrollExtent = _recomputeOffsets();
        // A full recompute rewrites every visible nid's slot, so the
        // array is authoritative even on a bulk frame.
        offsetsAuthoritative = true;
        stickyMeasurementMovedOffsets = true;
        if (_maxStickyDepth > 0 && !hasAnimations) {
          _sticky.precomputeStableSubtreeBottoms(
            visibleNodes: visibleNodes,
            nodeOffsetsByNid: _nodeOffsetsByNid,
            nodeExtentsByNid: _nodeExtentsByNid,
          );
          _sticky.dirty = false;
        }
      }
      // Always write the newly-created sticky children's layoutOffset,
      // they were outside the cache region during Pass 1 and never had it set.
      for (final nodeId in newStickyNodes) {
        final child = getChildForNode(nodeId);
        if (child == null) continue;
        final nid = _controller.nidOf(nodeId);
        final visIdx = _controller.visibleIndexOfNid(nid);
        if (visIdx < 0) continue;
        final parentData = child.parentData! as SliverTreeParentData;
        // Write the structural authority, never a raw per-nid slot:
        // these nids are outside the cache region by construction, so
        // on a bulk frame their offset slots are stale.
        // `_structuralOffsetAt` is the same authority
        // `_stickyFreshOffsetAt` hands the re-probe, so write and
        // probe cannot disagree.
        final structural = _structuralOffsetAt(visIdx, nid);
        parentData.layoutOffset = structural;
        assert(() {
          if (parentData.layoutOffset != structural) {
            debugStickyOffsetAuthorityMismatchCount++;
          }
          return true;
        }());
      }

      // Re-probe, and ONLY here. Force-creating measured children, which
      // can change `_nodeExtentsByNid` and therefore every offset after
      // them, is the one thing between the first walk and now that can
      // move the probe's inputs. A never-measured candidate also entered
      // the first walk with `getEstimatedExtent`'s `defaultExtent`
      // fallback and needs its real height reflected in `pinnedY`.
      _sticky.computeStickyHeaders(
        scrollOffset: scrollOffset,
        overlap: constraints.overlap,
        visibleNodes: visibleNodes,
        nodeOffsetsByNid: _nodeOffsetsByNid,
        nodeExtentsByNid: _nodeExtentsByNid,
        findFirstVisibleIndex: _findFirstVisibleIndex,
        // Re-evaluated here rather than reused from the first probe:
        // the force-create block above can flip the authority mid-layout
        // (`_materializeBulkStaleExtents` + `_recomputeOffsets` drop the
        // fast path and refresh EVERY per-nid slot, so the getter then
        // correctly serves the fall-off cumulative or the arrays).
        freshOffsetAt: _stickyFreshOffsetAt,
      );
    }

    // The consume placed its rows by the extents held before this
    // layout's measurements; re-base its slides on the measured positions
    // now that every measurement source has run, and before the
    // correction below can abort the layout (its re-run consumes nothing).
    if (consumeFinish != null) {
      _finishConsumedBaseline(
        consumeFinish,
        // A full recompute after a sticky measurement leaves every slot
        // fresh; Pass 2's moves rows from its first changed one on.
        firstMovedIndex: stickyExtentsChanged ? 0 : firstChangedIdx,
        correctedAboveAnchor:
            aboveAnchorDelta.abs() > _kScrollCorrectionEpsilon
            ? aboveAnchorDelta
            : 0.0,
        remeasured: remeasured!,
      );
    }
    // The scroll's normalization and the consume's ghost re-evaluation
    // above aimed edge slides on tops read before these measurements.
    if (scrollPromoted != null || _composer.hasGhosts) {
      _reaimEdgeSlidesOnMeasurement(
        promoted: scrollPromoted,
        viewport: currentViewport,
      );
    }

    // ────────────────────────────────────────────────────────────────────────
    // Calculate paint extent
    // ────────────────────────────────────────────────────────────────────────
    // H1: emit the anchor-preserving correction ONCE, after both
    // measurement sources. Never refused here: both recorded their
    // above-anchor residual only under `canCorrectScroll`, and a layout
    // that could not correct held it back instead.
    final bool heldBackForBudget = measurementHeldBack && correctionsAllowed;
    if (aboveAnchorDelta.abs() > _kScrollCorrectionEpsilon) {
      assert(canCorrectScroll);
      _correctionsThisFrame++;
      // Replicate the settled checkpoint so the same-frame re-run starts
      // consistent: without these, the re-run would force a redundant
      // full Pass 1 walk (visible-count mismatch) or reuse a stale total
      // on the pure-scrolling branch.
      _lastVisibleNodeCount = visibleNodes.length;
      _lastTotalScrollExtent = totalScrollExtent;
      _animationsWereActive = hasAnimations;
      geometry = SliverGeometry(scrollOffsetCorrection: aboveAnchorDelta);
      childManager?.didFinishLayout();
      return;
    }
    if (heldBackForBudget) {
      // A measurement held back for a running slide waits instead for
      // the layout the slide's settle runs.
      _scheduleCorrectionFollowUp();
    }

    // Refresh parentData (layoutOffset, indent, visibleExtent) for
    // children mounted in a prior frame that admission did not admit this
    // frame, i.e. every mounted row with `_inCacheRegionByNid[nid] == 0`,
    // whether it sits outside [cacheStartIndex, cacheEndIndex) or inside a
    // span the bulk collapse's prefix hop skipped. The admission cap
    // deliberately limits *new* mounts to prevent mass-mounting during
    // large expansions, but already-mounted rows below an expanding or
    // collapsing subtree keep their stale parentData and would otherwise
    // paint at stale positions until something re-admits them to cache.
    //
    // Placed after the sticky pass so any _recomputeOffsets triggered by
    // stickyExtentsChanged has already landed in _nodeOffsetsByNid /
    // cumulatives before we write to parentData.
    //
    // Runs UNCONDITIONALLY when there are mounted children, gating on
    // `hasAnimations || hasActiveSlides` leaves a staleness window. A
    // structural mutation that installs no slides (e.g. a rapid cascaded
    // toggle whose composedY/X both round to 0, so the engine clears the
    // entry) updates parentData only for in-cache rows; a following pure
    // scroll then sees neither flag set and skips the refresh. Three ways
    // that shows up:
    //
    //   * Stale `layoutOffset`: the row paints at its OLD structural Y,
    //     "stuck until I scroll again".
    //   * Stale `indent` on a depth-changing reparent: painted X =
    //     `parentData.indent + slideDeltaX` resolves to
    //     `oldIndent + (oldIndent - newIndent)` at slide t=0.
    //   * Stale `visibleExtent`: `_paintRow`'s clip-and-translate slices
    //     the wrong portion of the child box.
    //
    // Cost is O(_children): bounded by the cache region plus retained
    // off-cache rows (edge ghosts, exit phantoms, slide-active rows),
    // NOT O(visibleNodes), which on a dense expandAll would walk 10^5
    // entries per frame for ~50 writes.
    //
    // In non-bulk mode `_nodeOffsetsByNid` is stale for off-cache rows, so
    // a fresh structural cumulative is computed on demand below.
    if (_children.isNotEmpty) {
      // Built LAZILY on the first off-cache, live, visible child the loop
      // actually encounters. On the common scroll frame every mounted
      // child is in-cache, so the O(N_visible) accumulation, a
      // Float64List(N+1) allocation plus N extent-chain resolutions, the
      // dominant steady-state cost for large trees if done
      // unconditionally, never runs.
      Float64List? freshCumulative;
      for (final nodeId in _children.keys) {
        debugLastParentDataRefreshIterationCount++;
        final child = _children[nodeId]!;
        final nid = _controller.nidOf(nodeId);
        if (nid < 0) {
          // Dead key: dropped by the eviction at the end of this layout.
          continue;
        }
        // Admitted children already had their parentData written by the
        // measurement loop. Skip them. Everything else reaching this line
        // has `_inCacheRegionByNid[nid] == 0`, and this loop is its ONLY
        // parentData write of the frame: the measurement loop iterates the
        // sparse admitted track, so it no longer calls [_layoutNodeChild]
        // on non-admitted rows inside [cacheStartIndex, cacheEndIndex).
        // Under a bulk collapse that population is not rare, it is every
        // mounted row in the hopped-over span, which is why the three
        // writes below (layoutOffset, indent, visibleExtent) resolve from
        // `controller.getIndent` and `controller.getCurrentExtentNid`, the
        // same chain [_layoutNodeChild] consumes via `getAnimatedExtent`.
        // Such a row is mounted but not laid out this frame, which is
        // already the normal state of every retained off-cache row (edge
        // ghosts, exit phantoms, slide-active rows) and is bounded by the
        // viewport-bounded paint and hit-test bands.
        //
        // EXCEPT when the sticky block's force-create measurement moved the
        // offsets: the measurement loop's writes predate that recompute, so
        // the skip would leave cache-region rows painting one frame at
        // pre-measure offsets while the sticky band uses post-measure ones.
        if (!stickyMeasurementMovedOffsets &&
            nid < _inCacheRegionByNid.length &&
            _inCacheRegionByNid[nid] != 0) {
          continue;
        }
        // A stale child (mounted, not admitted this frame) may have been
        // rebuilt this frame with a layout-affecting change: the make-room
        // placeholder swap (H5) does exactly that to every mounted row of
        // the dragged subtree, admitted or not. A child the eviction at the
        // end of this layout keeps, a pinned row or one an animation
        // holds, still reaches this frame's semantics flush, which
        // asserts, while merging a node's semantics children, that none of
        // their render objects still needs layout, so lay it out here with
        // the constraints [_layoutNodeChild] would use. A clean child
        // early-outs inside `layout`, so the steady state pays a few
        // comparisons per stale row. No extent write: the row is off the
        // painted surface and its stored extent stays authoritative.
        {
          final indent = controller.getIndentNid(nid);
          final w = math.max(0.0, constraints.crossAxisExtent - indent);
          child.layout(
            BoxConstraints(
              minWidth: w,
              maxWidth: w,
              minHeight: 0.0,
              maxHeight: double.infinity,
            ),
            parentUsesSize: true,
          );
        }
        final visIdx = _controller.visibleIndexOfNid(nid);
        if (visIdx < 0) {
          // Mounted but no longer in visible order, happens transiently
          // during structure changes. Eviction sweeps it next.
          continue;
        }
        final double offset;
        if (stickyMeasurementMovedOffsets) {
          // The sticky block's full `_recomputeOffsets` just rewrote every
          // visible nid's slot, so the array is authoritative for in-cache
          // and off-cache rows alike; no cumulative needs building. (The
          // bulk fast path cannot be active here: the sticky block
          // materializes stale bulk extents before recomputing, which
          // invalidates the cumulatives.)
          offset = _nodeOffsetsByNid[nid];
        } else if (_bulkCumulativesValid) {
          // Bulk-only fast path: per-nid offset slots are not kept fresh
          // for out-of-cache-region nids, derive from cumulatives.
          offset = _offsetAtVisibleIndex(visIdx);
        } else if (!offsetsAuthoritative) {
          // Bulk frame that left the fast path mid-frame: the slots
          // before the first changed row are still the previous
          // non-bulk frame's, so derive from a fresh cumulative.
          final cumulative =
              freshCumulative ??= _buildParentDataRefreshCumulative(
                visibleNodes.length,
              );
          offset = cumulative[visIdx];
        } else {
          // Non-bulk: the per-nid slot is authoritative for off-cache
          // rows too (see `offsetsAuthoritative` above), which spares the
          // O(N_visible) prefix sum this used to build on EVERY frame
          // that force-mounted a pinned header outside the cache region.
          offset = _nodeOffsetsByNid[nid];
          assert(() {
            // Cross-check against the cumulative under the invariant
            // suites only: building it here unconditionally would
            // reintroduce the cost in debug and defeat the perf pin.
            if (!TreeController.debugFullConsistencyChecks) {
              return true;
            }
            final cumulative =
                freshCumulative ??= _buildParentDataRefreshCumulative(
                  visibleNodes.length,
                );
            assert(
              cumulative[visIdx] == offset,
              "_nodeOffsetsByNid stale for off-cache nid $nid: slot "
              "$offset, cumulative ${cumulative[visIdx]}",
            );
            return true;
          }());
        }
        final parentData = child.parentData! as SliverTreeParentData;
        parentData.layoutOffset = offset;
        // Refresh indent + visibleExtent against the controller's live
        // values. Both are read directly from the controller (no per-
        // child layout call required), matching the assignments
        // `_layoutNodeChild` would have performed on a cache-region row.
        // `controller.getIndent` reads `getDepth(key) * indentWidth`,
        // and `controller.getCurrentExtentNid` resolves the
        // bulk, then operation-group, then standalone, then fullExtent chain,
        // the
        // same chain `_layoutNodeChild` consumes via `getAnimatedExtent`.
        parentData.indent = controller.getIndent(nodeId);
        parentData.visibleExtent = controller.getCurrentExtentNid(nid);
      }
    }

    // The reported extent is the rows' total plus this host's running
    // extent-debt terms, which ease a batch's joined and left rows and the
    // new heights it measures from the total shown before it, and never
    // less than the lowest painted bottom, so a row sliding against a debt
    // on another clock never paints past the sliver's end. It reads this
    // layout's parentData, which the refresh above has written for every
    // mounted row.
    final double reportedExtent = math.max(
      0.0,
      math.max(
        totalScrollExtent + controller.extentDebtOf(this),
        _lowestPaintedBottom(currentViewport),
      ),
    );

    // Rows are contiguous by construction: every Pass 1 branch writes
    // offset(i+1) = offset(i) + extent(i), and the bulk fast path's
    // cumulatives are prefix sums by definition
    // (`_rebuildBulkCumulatives`). The visible portion of a contiguous
    // [0, reportedExtent) band is therefore exactly the sliver-protocol
    // intersection, with no per-row walk and no dependence on per-nid
    // slot freshness (under the bulk-only fast path, off-cache slots are
    // stale; reading them under-reported this extent and let a following
    // sliver paint inside the tree).
    double paintExtent = calculatePaintOffset(
      constraints,
      from: 0.0,
      to: reportedExtent,
    );

    // Ensure paintExtent covers sticky headers. Sticky headers
    // paint at pinnedY (near viewport top) but content may have scrolled far
    // enough that the natural paint extent doesn't cover them, causing
    // clipping.
    bool stickyInflationClamped = false;
    for (final sticky in _sticky.headers) {
      final stickyBottom = sticky.pinnedY + sticky.extent;
      if (stickyBottom > remainingPaintExtent) {
        // This header wants more than our paint budget. We cannot relocate
        // it here (pinnedY is final), so flag visual overflow.
        //
        // What that flag does NOT do is bound us to `paintExtent`: the
        // viewport's clip is to its OWN rect (`Offset.zero & size` in
        // `RenderViewportBase.paint`), not to any sliver's paint extent, so
        // it can never stop one sliver painting into a neighbour's band.
        // The bleed into the next sliver is prevented by Pass B's
        // `bottomCut` clamp against `paintExtent`, which is unconditional;
        // this flag only decides whether the viewport clips at its own
        // edges.
        stickyInflationClamped = true;
      }
      if (stickyBottom > paintExtent) paintExtent = stickyBottom;
    }

    // Bound by both the viewport's remaining paint budget AND the sliver's own
    // maxPaintExtent (= reportedExtent below). Sticky inflation above can
    // push paintExtent above reportedExtent for a short tree with a tall
    // header; without this second cap, `SliverGeometry.debugAssertIsValid`
    // fails on `paintExtent <= maxPaintExtent`.
    paintExtent = paintExtent.clamp(
      0.0,
      math.min(remainingPaintExtent, reportedExtent),
    );

    geometry = SliverGeometry(
      scrollExtent: reportedExtent,
      paintExtent: paintExtent,
      maxPaintExtent: reportedExtent,
      // Protocol: the cache-region portion THIS sliver consumes,
      // accounts for where the cache region starts relative to the
      // sliver, unlike min(remainingCacheExtent, totalScrollExtent),
      // which over-reports once the sliver is scrolled past the cache
      // origin and starves every subsequent sliver's cache budget.
      cacheExtent: calculateCacheOffset(
        constraints,
        from: 0.0,
        to: reportedExtent,
      ),
      // Overflow means: our painted region would exceed the portion of the
      // scroll extent visible within our own paintExtent. Comparing against
      // remainingPaintExtent (which includes space occupied by later slivers)
      // gave false negatives and missed clipping. Also flag when a sticky
      // header's inflated bottom was clamped against remainingPaintExtent.
      // The `scrollOffset > 0` clause mirrors RenderSliverMultiBoxAdaptor:
      // when the first visible row starts before scrollOffset, it paints at
      // a negative y relative to the sliver's paint origin. Without this
      // flag, the viewport skips its clip layer and the partial top row
      // spills above the sliver, visible at max scroll extent, where the
      // "content extends below" clause is false.
      hasVisualOverflow:
          stickyInflationClamped ||
          scrollOffset + paintExtent <
              math.max(totalScrollExtent, reportedExtent) ||
          scrollOffset > 0.0,
    );

    if (!heldBackForBudget) {
      _correctionsThisFrame = 0;
    }
    _lastVisibleNodeCount = visibleNodes.length;
    _lastTotalScrollExtent = totalScrollExtent;
    _animationsWereActive = hasAnimations;

    _evictUnretainedChildren();
    childManager?.didFinishLayout();
  }

  /// The most children one layout drops; a layout that leaves more
  /// schedules another, so a large sweep spreads over frames.
  static const int _maxEvictionsPerLayout = 200;

  /// Drops the children this layout does not keep, through
  /// [TreeChildManager.removeChild] inside the layout, as Flutter's own
  /// slivers drop theirs in [RenderSliverMultiBoxAdaptor.collectGarbage]:
  /// the frame's [BuildOwner.finalizeTree] then disposes their elements,
  /// so none is left deactivated for the next pointer event to reach.
  ///
  /// A child whose node the controller no longer has always goes. A child
  /// [isNodeRetained] does not hold goes only while no enter, exit or
  /// extent animation and no FLIP slide runs, so a row keeps its element
  /// until its animation settles; the settle tick's layout drops it.
  ///
  /// The slide gate reads [TreeController.hasActiveFlipSlides], FLIP only,
  /// not the composed [TreeController.hasActiveSlides]: a make-room
  /// preview offset is HELD rather than decaying, so the composed flag
  /// stays true from a drag's first resolve to its release and would keep
  /// every row an autoscroll passed mounted until the drop. Rows a preview
  /// shifts need no gate, because layout admits them (see
  /// [admittedSlideBound]) and the cache-region check keeps them. The FLIP
  /// gate covers a row whose slide settles while a following batch's
  /// slide has not installed yet.
  void _evictUnretainedChildren() {
    final manager = childManager;
    if (manager == null || _children.isEmpty) {
      return;
    }
    final settled =
        !_controller.hasActiveAnimations && !_controller.hasActiveFlipSlides;
    final evict = <TKey>[];
    for (final id in _children.keys) {
      if (_controller.getNodeData(id) == null ||
          (settled && !isNodeRetained(id))) {
        evict.add(id);
        if (evict.length == _maxEvictionsPerLayout) {
          break;
        }
      }
    }
    if (evict.isEmpty) {
      return;
    }
    invokeLayoutCallback<SliverConstraints>((SliverConstraints constraints) {
      for (final id in evict) {
        manager.removeChild(id);
      }
    });
    if (evict.length == _maxEvictionsPerLayout) {
      // Marking now would be a no-op inside this layout.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (attached) {
          markNeedsLayout();
        }
      });
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PAINTING
  // ══════════════════════════════════════════════════════════════════════════

  int _findFirstVisibleIndex(double scrollOffset) {
    final n = _controller.visibleNodeCount;
    if (n == 0) return 0;

    int low = 0;
    int high = n - 1;

    // Fast path: bulk cumulatives match the current visible count.
    if (_bulkCumulativesValid && _bulkCumulativesCount == n) {
      while (low < high) {
        final mid = (low + high) ~/ 2;
        final offsetEnd = _offsetAtVisibleIndex(mid + 1);
        if (offsetEnd <= scrollOffset) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      return low;
    }

    // Slow path after exiting bulk: per-nid arrays are fresh only
    // for cache-region nids. Out-of-layout callers (TreeReorderController
    // via findRowAtPaintedY) read this race. Materialize a one-shot
    // cumulative; cache by structureGeneration ONLY when no animation
    // is in flight, getCurrentExtentNid ticks every animation frame
    // for bulk members and the structureGeneration alone does not
    // capture that change.
    if (_lastFrameUsedBulkCumulatives) {
      final cum = _ensureFindFirstScratchCumulative();
      while (low < high) {
        final mid = (low + high) ~/ 2;
        if (cum[mid + 1] <= scrollOffset) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      return low;
    }

    // Last frame was non-bulk: per-nid arrays were fully populated.
    final orderNids = _controller.orderNidsView;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      final nid = orderNids[mid];
      final offset = _nodeOffsetsByNid[nid];
      final extent = _nodeExtentsByNid[nid];

      if (offset + extent <= scrollOffset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  /// The rows Pass A.7 will repaint this frame, and therefore exactly
  /// the rows Pass A must skip. ONE definition, called from both
  /// `paint` and `hitTestChildren`: a predicate applied on one side only
  /// produces a row that no pass paints (an EXITING anchor is painted by
  /// Pass A but would be skipped by an A.7-side filter). Iterates the
  /// EXIT-ghost records' anchors ONLY (deduped), never
  /// `_phantomClipAnchors.values`, which holds ENTRY-phantom anchors
  /// that must NOT be repainted on top of an emerging entry row.
  /// `hasSlides` is the COMPOSED flag at both call sites (M10's rule for
  /// outer pre-filters: they only skip work, the per-entry state is
  /// authoritative).
  List<({TKey key, int nid, RenderBox child})>? _computeA7Anchors({
    required double remainingPaintExtent,
    required bool hasSlides,
  }) {
    if (_phantomExitGhosts == null ||
        _phantomExitGhosts!.isEmpty ||
        !hasSlides) {
      return null;
    }
    List<({TKey key, int nid, RenderBox child})>? out;
    final seenAnchors = <TKey>{};
    for (final ghost in _phantomExitGhosts!.values) {
      // Clipped ghosts are already excluded from the anchor's band by
      // the EXIT clip (`_resolvePhantomAnchorBounds`, role: exit), so
      // the header needs no repaint on top of them. Only an EDGE-painted
      // ghost (which takes the unclipped tail of Pass A.5) can overlap
      // the band.
      if (ghost.clipped) continue;
      final anchorKey = ghost.anchor;
      if (!seenAnchors.add(anchorKey)) continue; // dedupe shared anchors
      final anchorNid = controller.nidOf(anchorKey);
      if (anchorNid < 0) continue; // freed key
      if (_sticky.isSticky(anchorNid)) continue; // Pass B owns it
      // Pass A.6 paints an edge-ghost anchor, after the exit ghosts.
      if (_paintsAsEdgeGhost(anchorKey, anchorNid)) continue;
      if (controller.isExitingNid(anchorNid)) continue; // animating out
      final anchorChild = _children[anchorKey];
      if (anchorChild == null) continue; // not mounted in-flow
      if (anchorChild.parentData is! SliverTreeParentData) continue;
      // The band is a CULLING input only: Pass A.7 paints through
      // `_paintRow` and applies no band clip of its own.
      final band = _anchorPaintedBounds(anchorKey);
      if (band == null) continue;
      if (band.top >= remainingPaintExtent) continue;
      if (band.top + band.height <= 0) continue;
      (out ??= []).add((key: anchorKey, nid: anchorNid, child: anchorChild));
    }
    return out;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Debug capture is paint-time-scoped: cleared each frame, rewritten
    // by Pass A.5 only for actively-sliding ghosts. Assert-guarded so
    // release builds skip the map churn entirely, @visibleForTesting
    // alone does not strip it.
    assert(() {
      debugLastPhantomGhostPaint.clear();
      debugLastPaintedStickyKeys.clear();
      debugLastPaintedStickyBands.clear();
      return true;
    }());
    if (geometry == null || geometry!.paintExtent == 0) return;

    final scrollOffset = constraints.scrollOffset;
    final remainingPaintExtent = constraints.remainingPaintExtent;
    final visibleNodes = controller.visibleNodes;
    final orderNids = controller.orderNidsView;

    // Hoist per-axis slide-activity checks out of the loop. When idle
    // (no slides in flight), the per-row deltas are guaranteed 0, skip
    // the lookups entirely. X-axis slides are rare even during slide
    // cycles (most reorders are same-depth) so a separate check
    // suppresses X reads in the common Y-only case.
    final hasSlides = controller.hasActiveSlides;
    final hasXSlides = hasSlides && controller.hasActiveXSlides;

    // Widen the paint iteration start by the active FLIP-slide overreach
    // so rows structurally before the viewport but painting INTO it (via
    // a positive slide delta) are not skipped. `_paintRow` already bails
    // on rows whose painted y lies past the viewport, so extra iterated
    // rows on the bottom edge are harmless. See the matching comment in
    // `performLayout` for why structural offsets alone aren't enough.
    // Summed bound, not max: see the matching performLayout comment.
    final slideOverreach = controller.composedSlideAbsDeltaBound;
    final startIndex = _findFirstVisibleIndex(scrollOffset - slideOverreach);

    // Pass A: Paint non-sticky nodes, MINUS the exit-ghost anchors
    // `_computeA7Anchors` selected: Pass A.7 paints each of those exactly
    // once, on top of the ghost. That skip and A.7's paint list are ONE
    // list by construction, so no row falls between the two passes, and
    // the skip sits ABOVE the sliding-bucket branch below so a selected
    // anchor cannot be bucketed AND repainted. An anchor that is itself an
    // edge-ghost row is never selected: Pass A skips it as one, and Pass
    // A.6 paints it, after the exit ghosts. Rows with a non-zero slide
    // delta are deferred to a second sub-pass so they paint on top of
    // static rows, without this, an upward-moving row that hasn't yet
    // crossed into its final index slot would be covered by siblings
    // sliding down past it. Among sliding rows, sort by ascending |delta|
    // so the row that moved the most (typically the just-dropped row)
    // paints last and lands on top. Ties preserve natural iteration order.
    final hasEdgeGhosts = _composer.hasGhosts;
    final a7Paints = _computeA7Anchors(
      remainingPaintExtent: remainingPaintExtent,
      hasSlides: hasSlides,
    );
    Set<int>? a7AnchorNids;
    if (a7Paints != null) {
      a7AnchorNids = <int>{for (final a in a7Paints) a.nid};
    }
    // Bounded iteration end, symmetric to the widened start:
    // structural offsets are monotonic in visible order and painted y
    // differs from structural by at most `slideOverreach`, so nothing at
    // or past this offset can paint inside the viewport, break instead
    // of paying a sticky check + hash probe for every below-viewport row.
    // Composer edge-ghost rows paint at the live viewport edge regardless
    // of structural position, but Pass A already skips the FLIP-live ones
    // (Pass A.6 iterates the small ghost registry), so the break cannot
    // drop one of those; a FLIP-settled ghost row falls through to
    // standard paint, and `paintBound` already carries the composed
    // overreach, so a row past this break cannot paint inside the paint
    // region at any composed offset.
    // Sticky headers likewise paint from their own pass.
    final paintBound = scrollOffset + remainingPaintExtent + slideOverreach;
    List<int>? slidingIndices;
    debugLastPaintIterationCount = 0;
    for (int i = startIndex; i < visibleNodes.length; i++) {
      debugLastPaintIterationCount++;
      final nid = orderNids[i];
      if (_structuralOffsetAt(i, nid) > paintBound) {
        break;
      }
      if (_sticky.isSticky(nid)) {
        continue;
      }
      if (a7AnchorNids?.contains(nid) ?? false) {
        continue; // painted by Pass A.7, exactly once
      }

      final nodeId = visibleNodes[i];

      final child = getChildForNode(nodeId);
      if (child == null) {
        assert(
          _debugAssertUnbuiltRowIsOffScreen(i: i, nid: nid, nodeId: nodeId),
        );
        continue;
      }

      // Paint-only FLIP slide delta: read from the controller on every
      // frame so localToGlobal / semantics (which can resolve between
      // ticks) always see the current value. Skipped entirely when no
      // slides are active.
      final slideDelta = hasSlides ? controller.getSlideDeltaNid(nid) : 0.0;
      final slideDeltaX = hasXSlides ? controller.getSlideDeltaXNid(nid) : 0.0;

      // Edge-ghost rows paint via the parallel edge-ghost pass at
      // `entry.edgeY + slideDelta`: skip standard paint so they don't
      // double-paint at the wrong (structural) position. BUT only while
      // the row still has a live FLIP delta to render there: the skip
      // mirrors Pass A.6's criterion and `GhostRegistry.pruneSettled`,
      // so the set Pass A skips is exactly the set Pass A.6 paints. The
      // question is FLIP-ONLY ([TreeController.getFlipSlideDeltaNid]),
      // never the composed delta: a held make-room preview offset on a
      // FLIP-settled ghost keeps the composed delta non-zero while Pass
      // A.6 declines the row, and a composed skip here left it painted
      // by NEITHER pass on every paint-only frame until the next layout
      // pruned the entry (unbounded while another FLIP kept ticking). A
      // settled ghost falls through to the composed test below and
      // paints at structural + FLIP + preview like any other row.
      if (hasEdgeGhosts && _paintsAsEdgeGhost(nodeId, nid)) {
        continue;
      }

      if (slideDelta != 0.0 || slideDeltaX != 0.0) {
        (slidingIndices ??= <int>[]).add(i);
        continue;
      }

      _paintRow(
        context: context,
        offset: offset,
        nid: nid,
        child: child,
        slideDelta: 0.0,
        slideDeltaX: 0.0,
        scrollOffset: scrollOffset,
        remainingPaintExtent: remainingPaintExtent,
      );
    }

    if (slidingIndices != null) {
      // Sort by Y delta only: X delta is bounded by indent (~24-200px
      // typical) and much smaller than Y; Y-only sort suffices for "row
      // that moved most paints last."
      slidingIndices.sort((a, b) {
        final da = controller.getSlideDeltaNid(orderNids[a]).abs();
        final db = controller.getSlideDeltaNid(orderNids[b]).abs();
        final cmp = da.compareTo(db);
        if (cmp != 0) return cmp;
        return a.compareTo(b);
      });
      for (final i in slidingIndices) {
        final nodeId = visibleNodes[i];
        final child = getChildForNode(nodeId);
        if (child == null) continue;
        // hasSlides is implicitly true here (slidingIndices is non-empty
        // means at least one row had a non-zero delta). Read directly.
        _paintRow(
          context: context,
          offset: offset,
          nid: orderNids[i],
          child: child,
          slideDelta: controller.getSlideDeltaNid(orderNids[i]),
          slideDeltaX: hasXSlides
              ? controller.getSlideDeltaXNid(orderNids[i])
              : 0.0,
          scrollOffset: scrollOffset,
          remainingPaintExtent: remainingPaintExtent,
        );
      }
    }

    // Pass A.5: Paint phantom-exit ghosts. These are rows that were
    // visible at staging time but are now hidden under a collapsed
    // parent; they slide INTO the parent's row and disappear behind
    // it. Iterated in a separate pass because they're not in
    // visibleNodes (they were purged when the move ran). Each ghost
    // is painted at the exit anchor's current painted position offset
    // by the ghost's own slide delta. The clip in `_paintRow`
    // (driven by _phantomClipAnchors) handles the "occluded by
    // parent" effect.
    final ghosts = _phantomExitGhosts;
    // Layout's Step 0a (_pruneSettledPhantomExitGhosts) handles cleanup;
    // paint stays read-only. When slides are idle, the map is empty by
    // the next layout's Step 0a, so we don't need to clear it here.
    if (ghosts != null && ghosts.isNotEmpty && hasSlides) {
      // Hoisted once for the whole pass: edge-anchored ghosts resolve
      // their base against it.
      final a5Viewport = _currentViewportSnapshot();
      // Read-only pass: Step 0a owns all mutation of the ghost maps (at
      // layout time), so iterating the map directly is safe, no
      // per-paint key-list allocation.
      for (final ghostEntry in ghosts.entries) {
        final ghostKey = ghostEntry.key;
        final ghost = ghostEntry.value;
        final anchorKey = ghost.anchor;
        final ghostNid = controller.nidOf(ghostKey);
        if (ghostNid < 0) {
          // Freed key: Step 0a reaps on next layout.
          continue;
        }
        final ghostSlide = controller.getSlideDeltaNid(ghostNid);
        final ghostSlideX = hasXSlides
            ? controller.getSlideDeltaXNid(ghostNid)
            : 0.0;
        // Settled by the one exit-ghost criterion: Step 0a reaps on next
        // layout.
        if (!_exitGhostIsLive(
          ghostNid: ghostNid,
          anchorKey: anchorKey,
          ghostDeltaX: ghostSlideX,
        )) {
          continue;
        }
        final ghostChild = getChildForNode(ghostKey);
        if (ghostChild == null) continue;
        // Shared base: SINGLE SOURCE OF TRUTH with the snapshot
        // augmentation in [snapshotVisibleOffsets] (see
        // [_exitGhostPaintedBaseScrollSpace] for both branches'
        // derivations, including why the anchor's SETTLED top, not the
        // live sliding band, is load-bearing for adjacent ghosts, and
        // the direction-aware tuck that composes with the consume-time
        // destination so `paintedY == baseline.y` at t=0).
        final base = _exitGhostPaintedBaseScrollSpace(
          ghostKey: ghostKey,
          ghost: ghost,
          viewport: a5Viewport,
        );
        if (base == null) continue; // truly orphaned anchor: skip as before
        final paintedY = base.y - scrollOffset + ghostSlide;
        final paintedX = base.x + ghostSlideX;
        // Skip if entirely outside the paint region.
        if (paintedY >= remainingPaintExtent) continue;
        if (paintedY + ghostChild.size.height <= 0) continue;
        final anchorChild = getChildForNode(anchorKey);
        if (anchorChild == null) {
          // Anchor unmounted (off-screen, beyond cache): the base above
          // resolved to the LIVE viewport edge (Pass A.6's model) so the
          // ghost slides off-screen instead of vanishing. No clip: there
          // is no on-screen band to clip to, and edge ghosts register no
          // _phantomClipAnchors entry.
          context.paintChild(ghostChild, offset + Offset(paintedX, paintedY));
          continue; // edge ghost painted; skip the anchor-relative tail
        }
        // Apply the EXIT clip so the ghost is bounded to the destination
        // header's painted band on its trailing side (far overhang
        // killed; the band itself is EXCLUDED by the clip, which is why
        // Pass A.7 skips clipped ghosts and repaints EDGE anchors only).
        // The clip reads the LIVE band, which [_anchorPaintedBounds]
        // builds with the anchor's COMPOSED delta (FLIP + held preview),
        // so occlusion tracks the header exactly where it is drawn this
        // frame. That is NOT the ghost's convergence top: the shared base
        // uses the anchor's SETTLED top, which carries the HELD preview
        // but not the decaying FLIP delta (see
        // [_exitGhostPaintedBaseScrollSpace]). The two therefore differ by
        // exactly the anchor's FLIP delta, and the preview term is COMMON
        // to both, which is what stops a ghost drifting out of its own
        // clip band for the length of a drag.
        final clipRect = _resolvePhantomAnchorBounds(
          nid: ghostNid,
          paintedY: paintedY,
          offset: offset,
          remainingPaintExtent: remainingPaintExtent,
          role: PhantomClipRole.exit,
        );
        final paintOffset = offset + Offset(paintedX, paintedY);
        // Debug capture for the far-overhang oracle (sliding-ghost-only;
        // sliver paint space, NOT offset by `offset`). Reached ONLY for a
        // sliding ghost (the settled-`continue` above precedes this), so
        // the map stays empty at settle by construction. Assert-guarded
        // so release builds skip both the LIVE-band read and the record
        // allocation per sliding ghost per frame.
        assert(() {
          final anchorBand = _anchorPaintedBounds(anchorKey);
          if (anchorBand != null) {
            debugLastPhantomGhostPaint[ghostKey] = (
              ghostRect: Rect.fromLTWH(
                paintedX,
                paintedY,
                ghostChild.size.width,
                ghostChild.size.height,
              ),
              clipRect: clipRect,
              anchorBand: Rect.fromLTWH(
                0,
                anchorBand.top,
                constraints.crossAxisExtent,
                anchorBand.height,
              ),
            );
          }
          return true;
        }());
        if (clipRect != null) {
          context.pushClipRect(
            needsCompositing,
            offset,
            clipRect,
            (ctx, off) => ctx.paintChild(ghostChild, paintOffset),
          );
        } else {
          context.paintChild(ghostChild, paintOffset);
        }
      }
    }

    // Pass A.6: Paint edge-anchor exit ghosts (live-edge-anchored
    // ghosts for long slide-OUTs). These rows ARE in visibleNodes but
    // skipped by the standard paint pass, their painted position is
    // `_composer.baseFor(key, currentViewport) + slideDelta` in
    // scroll-space, recomputed against the live viewport so the ghost
    // stays pinned to the live edge under concurrent scrolling. As the
    // slide settles, the row converges on the viewport edge and is
    // then lazily pruned (no visible cut because the row's structural
    // position is far off-screen).
    // Layout's Step 0b (`_composer.ghosts.pruneSettled` / `clearAll` when
    // idle) handles cleanup; paint stays read-only.
    if (_composer.hasGhosts && hasSlides) {
      final viewport = _currentViewportSnapshot();
      // Read-only pass: Step 0b owns registry mutation (layout time), so
      // no per-paint key-list snapshot is needed.
      for (final ghostKey in _composer.ghosts.activeKeys) {
        final entry = _composer.ghosts.entryFor(ghostKey);
        if (entry == null) continue;
        final ghostNid = controller.nidOf(ghostKey);
        if (ghostNid < 0) {
          // Freed key: Step 0b reaps on next layout.
          continue;
        }
        // Defensive: if a ghost row is also a sticky header, let the
        // sticky pass handle it (paints at pinned structural y). Edge
        // ghost behaviour is lost for this row, but no double-paint.
        // Sticky + slide-OUT-to-far-off-screen is uncommon.
        if (_sticky.isSticky(ghostNid)) continue;
        final ghostSlide = controller.getSlideDeltaNid(ghostNid);
        final ghostSlideX = hasXSlides
            ? controller.getSlideDeltaXNid(ghostNid)
            : 0.0;
        // Settled: Step 0b reaps on next layout.
        //
        // FLIP-only, and it MUST match `GhostRegistry.pruneSettled`'s
        // criterion: that decides whether the row stays a ghost, this
        // decides whether it paints as one, so two different deltas here
        // let the pair disagree. Both directions are reachable:
        //
        //   - FLIP live, composed zero (a preview offset cancelling the
        //     delta): the registry keeps the ghost, so paint must draw it
        //     rather than drop the row for a frame. Composed zero puts it
        //     at the edge base, which is exactly where it belongs.
        //   - FLIP settled, composed non-zero (a preview offset on a
        //     finished slide): the ghost is retiring, and painting it at
        //     the edge displaced by a make-room offset would be wrong.
        //     The reap lands on the next layout, which can be a frame
        //     away while other slides keep ticking paint-only.
        //
        // The painted offset below stays COMPOSED: painted position is
        // structural + FLIP + preview everywhere, without exception.
        if (!_paintsAsEdgeGhost(ghostKey, ghostNid)) {
          continue;
        }
        final ghostChild = getChildForNode(ghostKey);
        if (ghostChild == null) continue;
        // The ghost paints from the live edge base instead of its
        // structural offset, and otherwise as Pass A paints a row: a
        // dropped parent kept in its box, an entry clip against the
        // anchor it is revealed from, and an animating row cut to its
        // visible extent.
        _paintRow(
          context: context,
          offset: offset,
          nid: ghostNid,
          child: ghostChild,
          slideDelta: ghostSlide,
          slideDeltaX: ghostSlideX,
          scrollOffset: scrollOffset,
          remainingPaintExtent: remainingPaintExtent,
          base: viewport.baseForEdge(entry.edge),
        );
      }
    }

    // Pass A.7: Header-occludes-ghost, for EDGE-painted ghosts ONLY. An
    // EDGE ghost takes the UNCLIPPED tail of Pass A.5, so it CAN paint
    // inside its anchor's band; repaint the anchor here, through
    // `_paintRow`, so it lands ON TOP. A CLIPPED ghost is skipped and
    // needs no repaint: `_resolvePhantomAnchorBounds` (role: exit)
    // already restricts it to the far side of the band in BOTH slide
    // directions, so no ghost pixel falls inside the band and the
    // anchor's Pass A paint stands unchallenged. `_ExitGhost` asserts
    // `(edge != null) ^ clipped`, so the two cases are exhaustive.
    // Sticky anchors are skipped here too, Pass B repaints them
    // deepest-first below. Each anchor is painted EXACTLY ONCE per
    // frame, by exactly one of {Pass A, Pass A.6 (an anchor that is
    // itself an edge-ghost row), Pass A.7 (any other non-sticky anchor of
    // an EDGE ghost, which `_computeA7Anchors` removes from Pass A), Pass
    // B (sticky)}.
    if (a7Paints != null) {
      for (final a in a7Paints) {
        _paintRow(
          context: context,
          offset: offset,
          nid: a.nid,
          child: a.child,
          slideDelta: hasSlides ? controller.getSlideDeltaNid(a.nid) : 0.0,
          slideDeltaX: hasXSlides ? controller.getSlideDeltaXNid(a.nid) : 0.0,
          scrollOffset: scrollOffset,
          remainingPaintExtent: remainingPaintExtent,
        );
      }
    }

    // Pass B: Paint sticky headers (deepest first so shallower paints on top).
    final paintExtent = geometry!.paintExtent;
    final stickyHeaders = _sticky.headers;
    for (int i = stickyHeaders.length - 1; i >= 0; i--) {
      final sticky = stickyHeaders[i];
      final child = getChildForNode(sticky.nodeId);
      if (child == null) continue;
      // An EXITING header is painted, deliberately. Do NOT reinstate a
      // `controller.isExiting` skip here: the set is rebuilt every layout,
      // so an exiting entry is a live decision by `computeStickyHeaders`,
      // and skipping it blanks the band while a section is being removed.
      // It retires on its own: as the subtree collapses, `pushUpY` falls and
      // the probe's `pinnedY + extent <= stackTop` gate drops it.

      // Don't paint a header that has been pushed entirely past the sliver's
      // paint region (e.g. by a tiny remainingPaintExtent near the bottom).
      if (sticky.pinnedY >= paintExtent) {
        continue;
      }

      // The header's visible band inside the sliver's paint region
      // [0, paintExtent), in the child's local coordinates. A retiring
      // header slides up through negative pinnedY (see
      // `_sticky_header_computer.dart`), and the sliver must not paint
      // above its own origin: with no overflow declared the viewport
      // pushes no clip, and even when it does, the region above this
      // sliver belongs to the preceding one.
      final double topCut = sticky.pinnedY < 0.0 ? -sticky.pinnedY : 0.0;
      // Bottom bound: the header's natural extent, or the remaining paint
      // region. Without this the header would spill into the next sliver
      // when pinnedY + extent > paintExtent.
      final double bottomCut = math.min(
        sticky.extent,
        paintExtent - sticky.pinnedY,
      );
      // For pinnedY >= 0 this is the old `clippedExtent <= 0`; for
      // pinnedY < 0 it reduces to the probe's own retirement gate. It
      // MUST NOT clamp to `child.size.height`: that drops the key from
      // `debugLastPaintedStickyKeys`, which `sticky_root_diff_repro_test`
      // asserts is never empty mid-diff.
      if (bottomCut <= topCut) {
        continue;
      }

      assert(() {
        debugLastPaintedStickyKeys.add(sticky.nodeId);
        debugLastPaintedStickyBands[sticky.nodeId] = Rect.fromLTRB(
          sticky.indent,
          sticky.pinnedY + topCut,
          sticky.indent + child.size.width,
          sticky.pinnedY + math.min(bottomCut, child.size.height),
        );
        return true;
      }());

      final paintOffset = offset + Offset(sticky.indent, sticky.pinnedY);
      if (topCut <= 0.0 && bottomCut >= child.size.height) {
        // L25.1: the clip cannot cut anything (not pushed up past the
        // origin, not clamped by the paint region, not
        // mid-extent-animation), so skip the push; with RepaintBoundary
        // rows it would allocate a ClipRectLayer per header per paint.
        // The three conditions are the three ways the band can be
        // narrower than the child, and the `topCut` one is why a
        // retiring header takes the clipped arm.
        //
        // Compared against `child.size.height`, not `sticky.extent`: the
        // two diverge while the header animates, and the clip is
        // load-bearing there. Deliberate visual change, recorded in the
        // changelog: a child that paints outside its box now shows that
        // overflow while pinned, as it already does in flow. That still
        // holds for a SETTLED header, which is the case it was written
        // about; mid-push-up the top of the overflow is now cut at the
        // sliver's origin, which is what the viewport clip already did
        // whenever it happened to be active.
        context.paintChild(child, paintOffset);
      } else {
        context.pushClipRect(
          needsCompositing,
          paintOffset,
          Rect.fromLTRB(0, topCut, child.size.width, bottomCut),
          (context, offset) {
            context.paintChild(child, offset);
          },
        );
      }
    }
  }

  /// Paints the visible row [nid] at its base plus [slideDelta]: [base]
  /// when given, the live viewport edge an edge ghost paints from (Pass
  /// A.6), else its structural `layoutOffset`. Whatever the base, a
  /// dropped parent stays in its box ([_droppedAnchorDelta]), a row
  /// revealed from behind an anchor is clipped to the side of it the row
  /// has emerged on ([_resolvePhantomAnchorBounds]), and an animating row
  /// is clipped to its visible extent.
  void _paintRow({
    required PaintingContext context,
    required Offset offset,
    required int nid,
    required RenderBox child,
    required double slideDelta,
    required double slideDeltaX,
    required double scrollOffset,
    required double remainingPaintExtent,
    double? base,
  }) {
    final parentData = child.parentData! as SliverTreeParentData;
    final nodeOffset = base ?? parentData.layoutOffset;
    final nodeExtent = parentData.visibleExtent;
    final delta = _droppedAnchors == null
        ? slideDelta
        : _droppedAnchorDelta(
            nid: nid,
            structuralTop: nodeOffset,
            slideDelta: slideDelta,
            visibleExtent: nodeExtent,
          );

    // A node whose painted position lies past the paint region can't be
    // visible; skip. The caller can't `break` on this, a later node might
    // have a negative slideDelta that puts it back in view.
    if (nodeOffset + delta >= scrollOffset + remainingPaintExtent) {
      return;
    }
    // Symmetric top-edge cull (L25.2): Pass A's start index is widened by
    // the slide overreach, so a large FLIP or a held make-room preview
    // reaches rows that sit entirely above the viewport with a zero
    // delta. Same sliver-scroll-space comparison as the guard above, and
    // the rule the ghost passes already apply.
    if (nodeOffset + delta + nodeExtent <= scrollOffset) {
      return;
    }

    final paintOffset =
        offset +
        Offset(
          parentData.indent + slideDeltaX,
          nodeOffset - scrollOffset + delta,
        );

    // Phantom-clip: if this row was installed with a phantom anchor (i.e.
    // a previously-hidden node now reparented into view), clip its paint
    // to the region outside the anchor's bounds so the anchor visually
    // occludes it. Direction: clip below the anchor for downward slides
    // (destination below anchor), above for upward. As the slide
    // progresses, the row emerges past the anchor's edge.
    final phantomAnchor = _resolvePhantomAnchorBounds(
      nid: nid,
      paintedY: nodeOffset - scrollOffset + delta,
      offset: offset,
      remainingPaintExtent: remainingPaintExtent,
      // In-flow entry phantom (collapsed-to-visible row emerging past its
      // anchor): plain half-plane clip. The band/far-overhang rule is
      // EXIT-only.
      role: PhantomClipRole.entry,
    );

    void paintChild(PaintingContext ctx, Offset off) {
      if (controller.isAnimatingNid(nid) && nodeExtent < child.size.height) {
        final yOffset = -(child.size.height - nodeExtent);
        ctx.pushClipRect(
          needsCompositing,
          off,
          Rect.fromLTWH(0, 0, child.size.width, nodeExtent),
          (ctx2, off2) {
            ctx2.paintChild(child, off2 + Offset(0, yOffset));
          },
        );
      } else {
        ctx.paintChild(child, off);
      }
    }

    if (phantomAnchor != null) {
      // Push a clip rect covering the visible region OUTSIDE the anchor's
      // painted bounds in the slide direction. The clip is in the local
      // coordinate space of the sliver's paint offset (offset.dy at the
      // top of the sliver in viewport coordinates).
      context.pushClipRect(
        needsCompositing,
        offset,
        phantomAnchor,
        (ctx, off) => paintChild(ctx, paintOffset),
      );
    } else {
      paintChild(context, paintOffset);
    }
  }

  /// Drops [_ExitGhost] records whose key has been freed (`nid < 0`),
  /// was re-promoted to visibility, or whose FLIP slide has settled (dual
  /// criterion: ghost AND anchor both at rest, where "at rest" means a
  /// zero FLIP delta and deliberately ignores a HELD make-room preview
  /// offset; see the criterion's own commentary below).
  ///
  /// Called from the start of `performLayout` every frame so dead
  /// entries can't accumulate while other slides are still in flight.
  /// Paint passes can iterate the map read-only after this runs.
  void _pruneSettledPhantomExitGhosts() {
    _clipAnchorsMigratedThisLayout = null;
    final ghosts = _phantomExitGhosts;
    if (ghosts == null || ghosts.isEmpty) return;
    ghosts.removeWhere((ghostKey, ghost) {
      final nid = controller.nidOf(ghostKey);
      if (nid < 0) {
        return true;
      }
      // Ghost re-promoted to visibility: any visibility-changing mutation
      // (not just baseline-staging ones, e.g. a non-animated expand of
      // the destination parent revealing an ADJACENT ghost whose own
      // slide delta is zero) puts the key back in visibleNodes, where
      // Pass A paints it structurally. Drop the record so Pass A.5 does
      // not paint the same RenderBox a second time, but MIGRATE the
      // EXIT clip into [_phantomClipAnchors] first: the re-promoted row
      // keeps emerging from behind its old anchor until its slide
      // settles, at which point the consume-time clip prune's own-slide
      // criterion reaps it (the entry-role semantics the clip map owns).
      if (controller.isVisible(ghostKey)) {
        if (ghost.clipped) {
          (_phantomClipAnchors ??= <TKey, TKey>{})[ghostKey] = ghost.anchor;
          (_clipAnchorsMigratedThisLayout ??= <TKey>{}).add(ghostKey);
        }
        return true;
      }
      return !_exitGhostIsLive(
        ghostNid: nid,
        anchorKey: ghost.anchor,
        ghostDeltaX: controller.getSlideDeltaXNid(nid),
      );
    });
    if (ghosts.isEmpty) {
      _phantomExitGhosts = null;
    }
    if (_phantomClipAnchors != null && _phantomClipAnchors!.isEmpty) {
      _phantomClipAnchors = null;
    }
  }

  /// Whether the exit ghost of [ghostNid], anchored on [anchorKey], is
  /// still live: the ghost has a FLIP Y delta or an X delta
  /// ([ghostDeltaX]), or its anchor has a FLIP Y delta. An ADJACENT ghost
  /// has no delta of its own from the start and stays live while its
  /// anchor, the destination header, slides up to absorb it; reaping it on
  /// its own delta would drop it on the first layout. An edge ghost's
  /// off-screen anchor has no delta, so the anchor term drops out.
  ///
  /// The one criterion of the exit-ghost lifecycle. Step 0a's prune
  /// ([_pruneSettledPhantomExitGhosts]), the consume's own prune in
  /// [_finishConsumedBaseline], Pass A.5's per-ghost paint gate,
  /// [applyPaintTransform]'s exit-ghost branch and [paintsExitGhost] all
  /// read it, so whether a row stays a ghost, paints as one, reports its
  /// transform as one and counts as painted for the controller cannot
  /// disagree: a split makes a row vanish for a frame or paint at a
  /// displaced band.
  ///
  /// The Y reads are FLIP-only ([TreeController.getFlipSlideDeltaNid]): a
  /// make-room preview offset is HELD rather than decaying
  /// (`_reorder_preview_engine.dart`), so a composed read would keep every
  /// exit ghost live for a whole drag, pinning its render box through
  /// [isNodeRetained] and keeping `findRowAtPaintedY` on its O(N) full
  /// scan. X needs no FLIP-only form: previews are Y offsets, so
  /// [TreeController.getSlideDeltaXNid] is already FLIP-only.
  bool _exitGhostIsLive({
    required int ghostNid,
    required TKey anchorKey,
    required double ghostDeltaX,
  }) {
    if (controller.getFlipSlideDeltaNid(ghostNid) != 0.0 ||
        ghostDeltaX != 0.0) {
      return true;
    }
    final anchorNid = controller.nidOf(anchorKey);
    return anchorNid >= 0 &&
        controller.getFlipSlideDeltaNid(anchorNid) != 0.0;
  }

  /// [TreeRenderHost] query: whether this sliver paints [key] as an edge
  /// ghost, by the predicate its paint passes apply ([_paintsAsEdgeGhost]).
  @override
  bool paintsEdgeGhost(TKey key) {
    final nid = controller.nidOf(key);
    return nid >= 0 && _paintsAsEdgeGhost(key, nid);
  }

  /// [TreeRenderHost] query: whether this sliver paints [key] as an exit
  /// ghost, by the criterion its paint pass applies ([_exitGhostIsLive]).
  @override
  bool paintsExitGhost(TKey key) {
    final ghost = _phantomExitGhosts?[key];
    if (ghost == null) {
      return false;
    }
    final nid = controller.nidOf(key);
    return nid >= 0 &&
        _exitGhostIsLive(
          ghostNid: nid,
          anchorKey: ghost.anchor,
          ghostDeltaX: controller.getSlideDeltaXNid(nid),
        );
  }

  /// The direction-aware EXIT convergence "tuck" (a non-negative scalar
  /// MAGNITUDE) for a phantom ghost sliding into its destination header.
  ///
  /// For the UPWARD / body-side approach (`slidUp == true`) of a card
  /// TALLER than its collapsed destination header, returns
  /// `max(0, ghostExtent - headerExtent)` so the EXIT ghost's convergence
  /// target is pushed an extra `tuck` px further up, its BOTTOM reaches
  /// the header band BOTTOM (full convergence, no last-frame pop). For the
  /// DOWNWARD approach (`slidUp == false`) or equal-height geometry the
  /// tuck is exactly 0, leaving the slide distance and convergence target
  /// unchanged.
  ///
  /// This is the SINGLE shared helper called by BOTH the consume-time
  /// destination injection AND the Pass A.5 paint anchor, so the two
  /// convergence sites cannot diverge, applying it at only one produces
  /// a visible jump at t=0.
  ///
  /// Pure: reads only settled extents via
  /// [TreeController.getEstimatedExtentNid]
  /// (NOT the animated `getCurrentExtentNid`, which is 0 mid-enter, the
  /// two-extent rule) and performs NO `_sticky` read and NO layout, so it
  /// is safe to call from BOTH `_consumeSlideBaselineIfAny` (where `_sticky`
  /// is stale) and `paint()`.
  double _exitTuckFor({
    required int ghostNid,
    required TKey anchorKey,
    required bool slidUp,
  }) {
    if (!slidUp) return 0.0;
    final anchorNid = _controller.nidOf(anchorKey);
    if (ghostNid < 0 || anchorNid < 0) return 0.0;
    final ghostExtent = _controller.getEstimatedExtentNid(ghostNid);
    final headerExtent = _controller.getEstimatedExtentNid(anchorNid);
    final tuck = ghostExtent - headerExtent;
    return tuck > 0 ? tuck : 0.0;
  }

  /// The anchor header's PAINTED band (top + height) in sliver PAINT
  /// space, or null when the anchor isn't mounted.
  ///
  /// When the anchor is currently sticky-pinned (its nid resolves to a
  /// fresh [StickyHeaderInfo] this frame), returns the pinned band
  /// (`info.pinnedY` / `info.extent`), exactly where Pass B paints the
  /// header, so an EXIT ghost converges on / is clipped against the
  /// header WHERE IT ACTUALLY APPEARS on screen under scroll. Otherwise
  /// returns the structural band (`layoutOffset - scrollOffset +
  /// anchorSlide` / child height).
  ///
  /// CONTRACT:
  ///  - Coordinates are sliver PAINT space: `scrollOffset` is ALREADY
  ///    subtracted. This is NOT the "sliver-local" space of
  ///    [ReorderRenderPort] (`findRowAtPaintedY`, `beginSlideBaseline`),
  ///    which is scroll space with the first row at 0. The two differ by
  ///    `constraints.scrollOffset`; mixing them yields an error that is
  ///    invisible while scrolled to the top.
  ///  - Safe from `paint()` and from GESTURE time. From layout only in
  ///    `_lowestPaintedBottom`, which runs after the sticky recompute and
  ///    reads the exit clip of each live exit record through
  ///    `_resolvePhantomAnchorBounds`.
  ///    The sticky set is recomputed by `computeStickyHeaders` LATE in
  ///    `performLayout`, strictly before any paint pass runs, so at paint
  ///    time it reflects this frame's layout, animating or not: the
  ///    recompute is unthrottled, so there is no stale-band window to
  ///    tolerate. At GESTURE time (`paintedRowBounds` for grab capture,
  ///    and `_computeA7Anchors` when `hitTestChildren` calls it) `_sticky`
  ///    holds the LAST PAINTED frame's values, which is what both callers
  ///    want: one wants the geometry the user pressed on, the other must
  ///    agree with what was painted. `hitTestChildren` reads the same
  ///    `_sticky` directly in its Phase 1 sticky pass, so this adds no
  ///    dependency it does not already have. It MUST NOT be called from
  ///    `_consumeSlideBaselineIfAny`, which runs at the START of
  ///    `performLayout`, before that recompute, where `_sticky` holds the
  ///    prior frame's value or null.
  ///  - Four call sites, in two groups. EXIT role, consuming the band as
  ///    GEOMETRY: Pass A.5 ghost paint, and the EXIT clip band in
  ///    `_resolvePhantomAnchorBounds` (which `_lowestPaintedBottom` reaches
  ///    at layout time). Selection and reporting, consuming
  ///    it as a BOUND only: `_computeA7Anchors`, which uses it to CULL an
  ///    anchor whose band is fully outside the paint region (Pass A.7
  ///    paints through `_paintRow` and applies no band clip of its own),
  ///    and `paintedRowBounds`, which converts it to sliver-local for
  ///    [ReorderRenderPort]. The ENTRY role keeps the structural read in
  ///    `_resolvePhantomAnchorBounds` and does NOT call this.
  ({double top, double height})? _anchorPaintedBounds(TKey anchorKey) {
    final anchorChild = _children[anchorKey];
    if (anchorChild == null) return null;
    final anchorParentData = anchorChild.parentData;
    if (anchorParentData is! SliverTreeParentData) return null;

    final anchorNid = _controller.nidOf(anchorKey);
    // Sticky-pinned destination (fresh this frame): use the painted band.
    if (anchorNid >= 0) {
      final info = _sticky.infoForNid(anchorNid);
      if (info != null) {
        return (top: info.pinnedY, height: info.extent);
      }
    }
    // Structural band: layoutOffset - scrollOffset + anchorSlide.
    final scrollOffset = constraints.scrollOffset;
    final anchorSlide = anchorNid >= 0
        ? _controller.getSlideDeltaNid(anchorNid)
        : 0.0;
    return (
      top: anchorParentData.layoutOffset - scrollOffset + anchorSlide,
      height: anchorChild.size.height,
    );
  }

  /// if no clip is needed (no phantom anchor recorded for this row, or
  /// the anchor isn't currently mounted).
  ///
  /// Returns a rect in coordinates LOCAL to the sliver's paint offset.
  /// The rect covers the entire viewport main-axis range EXCEPT the
  /// anchor's painted Y range, depending on slide direction, either
  /// the region above the anchor (for upward slides) or below (for
  /// downward).
  Rect? _resolvePhantomAnchorBounds({
    required int nid,
    required double paintedY,
    required Offset offset,
    required double remainingPaintExtent,
    required PhantomClipRole role,
  }) {
    final key = _controller.keyOfNid(nid);
    if (key == null) return null;

    // Anchor resolution is per-role: EXIT clips live inside
    // the consolidated [_ExitGhost] record; ENTRY clips live in
    // [_phantomClipAnchors].
    final TKey anchorKey;
    _ExitGhost<TKey>? exitGhost;
    if (role == PhantomClipRole.exit) {
      exitGhost = _phantomExitGhosts?[key];
      if (exitGhost == null || !exitGhost.clipped) return null;
      anchorKey = exitGhost.anchor;
    } else {
      final entryAnchor = _phantomClipAnchors?[key];
      if (entryAnchor == null) return null;
      anchorKey = entryAnchor;
    }

    final width = constraints.crossAxisExtent;

    if (role == PhantomClipRole.exit) {
      // EXIT role: a row purged from `visibleNodes` sliding
      // INTO a collapsed header to DISAPPEAR. Clip the ghost on its
      // TRAILING half-plane but bounded so NOTHING is visible on the FAR
      // side past the destination header's PAINTED band, kills the
      // far overhang of a tall card. The band itself needs no occluder:
      // this role is reached ONLY for a CLIPPED record (the null return
      // above), and both branches below drop `[bandTop, bandBottom]`
      // from the visible rect, which is exactly why Pass A.7 skips
      // clipped ghosts. No minimum-visible floor.
      //
      // The painted band is read at PAINT time (sticky `pinnedY` when
      // pinned, else structural) via `_anchorPaintedBounds`, so this
      // tracks the header's on-screen position every frame.
      final band = _anchorPaintedBounds(anchorKey);
      if (band == null) return null;
      final bandTop = band.top;
      final bandBottom = band.top + band.height;
      // Select the trailing side from the PERSISTED direction flag, NOT
      // an instantaneous `paintedY` vs `bandTop` comparison. With the
      // upward tuck, the converged `paintedY` (= bandTop - tuck) drops
      // BELOW `bandTop`, so an instantaneous test would flip to the
      // downward branch mid-slide and re-expose the trailing-below region
      // (a one-frame pop). The persisted flag is stable across that
      // crossover.
      final slidUp = exitGhost!.slidUp;
      if (slidUp) {
        // Ghost came from below, sliding UP into the header. Visible =
        // [bandBottom, remainingPaintExtent] ALWAYS, clipping away
        // everything above bandBottom kills both the far overhang above
        // bandTop AND, once tucked, collapses the trailing region to empty.
        if (remainingPaintExtent <= bandBottom) return Rect.zero;
        return Rect.fromLTRB(0, bandBottom, width, remainingPaintExtent);
      } else {
        // Ghost came from above, sliding DOWN into the header. Visible =
        // [0, bandTop] (unchanged downward behavior).
        if (bandTop <= 0) return Rect.zero;
        return Rect.fromLTRB(0, 0, width, bandTop);
      }
    }

    // ── ENTRY role: plain half-plane against the anchor's raw box. A
    //    previously-hidden node reparented INTO view that must EMERGE
    //    past its anchor. Deliberately does NOT call
    //    `_anchorPaintedBounds` and does NOT apply the band/far-overhang
    //    rule, both are EXIT-only.
    final anchorChild = _children[anchorKey];
    if (anchorChild == null) return null;
    final anchorParentData = anchorChild.parentData;
    if (anchorParentData is! SliverTreeParentData) return null;

    // A freed anchor is painted by no pass, so it hides nothing. Its box
    // stays mounted through the layout that frees it, until
    // `_evictUnretainedChildren` drops it, so without this answer a
    // layout-time read, the extent bound `_lowestPaintedBottom`, would cut
    // a row by a clip paint never applies.
    final anchorNid = _controller.nidOf(anchorKey);
    if (anchorNid < 0) return null;
    final scrollOffset = constraints.scrollOffset;
    final anchorSlideDelta = _controller.getSlideDeltaNid(anchorNid);
    // An anchor that slides out as an edge ghost paints from the live
    // viewport edge, not from its structural offset.
    final anchorBase = _paintBaseOf(
      key: anchorKey,
      nid: anchorNid,
      layoutOffset: anchorParentData.layoutOffset,
    );
    // A dropped parent occludes with its painted part, the slot it shrinks
    // in, and hides every row it reveals until it begins to shrink. A row
    // above that part keeps what lies above it, a row below keeps what
    // lies below; a row level with its top belongs below once the row has
    // left the parent's staged top, as one sliding out from behind it has.
    final dropped = _droppedAnchors?[anchorKey];
    if (dropped != null && !_sticky.isSticky(anchorNid)) {
      final extent = anchorParentData.visibleExtent;
      if (extent >= dropped.extent - 0.01) {
        return Rect.zero;
      }
      final partTop =
          anchorBase -
          scrollOffset +
          _droppedAnchorDelta(
            nid: anchorNid,
            structuralTop: anchorBase,
            slideDelta: anchorSlideDelta,
            visibleExtent: extent,
          );
      final partBottom = partTop + extent;
      final keepsBelow =
          paintedY > partTop + 0.01 ||
          (paintedY >= partTop - 0.01 &&
              paintedY > dropped.top - scrollOffset + 0.01);
      if (keepsBelow) {
        if (remainingPaintExtent <= partBottom) return Rect.zero;
        return Rect.fromLTRB(0, partBottom, width, remainingPaintExtent);
      }
      if (partTop <= 0) return Rect.zero;
      return Rect.fromLTRB(0, 0, width, partTop);
    }

    // Anchor's current painted Y in sliver PAINT space (relative to the
    // start of this sliver's paint region, i.e. scrollOffset subtracted).
    final anchorPaintedY = anchorBase - scrollOffset + anchorSlideDelta;
    final anchorHeight = anchorChild.size.height;

    // Clip direction = "side of the anchor where painted lies."
    //
    // For ENTRY (row sliding FROM anchor TO destination): painted starts
    // at anchor and moves toward destination. After the install frame
    // painted is on the destination side of anchor, so clip to that side.
    // The anchor occludes the row's start of trajectory.
    //
    // Visible region = the half-plane on the side where painted Y
    // currently sits relative to anchor's Y range.
    if (paintedY > anchorPaintedY) {
      // Painted below anchor: visible region = y >= anchor.bottom.
      final clipTop = anchorPaintedY + anchorHeight;
      final clipBottom = remainingPaintExtent;
      if (clipBottom <= clipTop) return Rect.zero;
      return Rect.fromLTRB(0, clipTop, width, clipBottom);
    } else if (paintedY < anchorPaintedY) {
      // Painted above anchor: visible region = y <= anchor.top.
      if (anchorPaintedY <= 0) return Rect.zero;
      return Rect.fromLTRB(0, 0, width, anchorPaintedY);
    } else {
      // Painted exactly at anchor: row entirely occluded by anchor's
      // row-height range. Empty clip = nothing painted.
      return Rect.zero;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HIT TESTING
  // ══════════════════════════════════════════════════════════════════════════

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final scrollOffset = constraints.scrollOffset;
    final visibleNodes = controller.visibleNodes;
    final orderNids = controller.orderNidsView;

    // Phase 1: Test sticky headers first (they're visually on top).
    // Iterate shallowest first (index 0) = topmost = first hit priority.
    for (final sticky in _sticky.headers) {
      final child = getChildForNode(sticky.nodeId);
      if (child == null) continue;
      if (controller.isExiting(sticky.nodeId)) continue;

      final localMain = mainAxisPosition - sticky.pinnedY;
      if (localMain < 0 || localMain >= sticky.extent) continue;

      final localCross = crossAxisPosition - sticky.indent;
      if (localCross < 0) continue;

      final hit = result.addWithAxisOffset(
        paintOffset: Offset(sticky.indent, sticky.pinnedY),
        mainAxisOffset: sticky.pinnedY,
        crossAxisOffset: sticky.indent,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
        hitTest:
            (
              SliverHitTestResult result, {
              required double mainAxisPosition,
              required double crossAxisPosition,
            }) {
              return child.hitTest(
                BoxHitTestResult.wrap(result),
                position: Offset(crossAxisPosition, mainAxisPosition),
              );
            },
      );

      if (hit) return true;
    }

    // Phase 2: Test normal nodes (skip sticky IDs). Widen the start by
    // the FLIP-slide overreach so a tap on a row whose structural y is
    // above the hit offset, but which has slid down into the tap point
    //, is still tested. The per-row `localMainAxisPosition` bounds
    // check below naturally skips non-overlapping rows, so iterating
    // extra rows at the top is cheap.
    // Summed bound, not max: see the matching performLayout comment.
    final slideOverreach = controller.composedSlideAbsDeltaBound;
    final hitOffset = scrollOffset + mainAxisPosition;
    final startIndex = _findFirstVisibleIndex(hitOffset - slideOverreach);

    // Hoist per-axis slide-activity checks (idle-state fast path).
    final hasSlides = controller.hasActiveSlides;
    final hasXSlides = hasSlides && controller.hasActiveXSlides;
    // Pass A.7 anchors form a third z-order bucket; the same selection
    // as paint, same COMPOSED `hasSlides` argument, same paint-region
    // bound, so the two call sites ask one question.
    final a7Paints = _computeA7Anchors(
      remainingPaintExtent: constraints.remainingPaintExtent,
      hasSlides: hasSlides,
    );
    Set<int>? a7AnchorNids;
    if (a7Paints != null) {
      a7AnchorNids = <int>{for (final a in a7Paints) a.nid};
    }
    // Per-row test shared by the idle single loop, the slide-active
    // z-ordered passes, and Phase 2b (edge ghosts).
    bool testRow(int i) {
      final nid = orderNids[i];
      final nodeId = visibleNodes[i];
      final child = getChildForNode(nodeId);
      if (child == null) return false;

      // Skip exiting nodes - they should not receive interactions
      // This prevents crashes when rapidly tapping delete buttons
      if (controller.isExitingNid(nid)) return false;

      final parentData = child.parentData! as SliverTreeParentData;
      // A row paint draws from the live viewport edge is hit there, by
      // paint's own predicate: an entry whose slide has settled waits
      // for the next layout's prune, and its row paints from its
      // structural offset meanwhile.
      final nodeOffset = _paintBaseOf(
        key: nodeId,
        nid: nid,
        layoutOffset: parentData.layoutOffset,
      );
      final nodeExtent = parentData.visibleExtent;

      // Shift the hit coordinate by the node's current slide delta so a
      // tap lands on the visually-displaced child rather than on the
      // structural position nobody sees during a slide. Skip the read
      // when no slides are in flight.
      final slideDelta = hasSlides ? controller.getSlideDeltaNid(nid) : 0.0;
      final slideDeltaX = hasXSlides ? controller.getSlideDeltaXNid(nid) : 0.0;
      final localMainAxisPosition =
          mainAxisPosition + scrollOffset - nodeOffset - slideDelta;
      if (localMainAxisPosition < 0) return false;
      if (localMainAxisPosition >= nodeExtent) return false;

      final localCrossAxisPosition =
          crossAxisPosition - parentData.indent - slideDeltaX;
      if (localCrossAxisPosition < 0) return false;

      final paintedMainOffset = nodeOffset - scrollOffset + slideDelta;
      final paintedCrossOffset = parentData.indent + slideDeltaX;

      // Paint clips an entry-phantom row to the region outside
      // its anchor's bounds; the clipped-away (occluded) portion must not
      // steal hits from the anchor covering it. Reject when the hit point
      // (already in sliver-local paint space, the space the clip rect is
      // computed in) lies outside the visible region.
      if (_phantomClipAnchors?.containsKey(nodeId) ?? false) {
        final clipRect = _resolvePhantomAnchorBounds(
          nid: nid,
          paintedY: paintedMainOffset,
          offset: Offset.zero,
          remainingPaintExtent: constraints.remainingPaintExtent,
          role: PhantomClipRole.entry,
        );
        if (clipRect != null &&
            !clipRect.contains(Offset(crossAxisPosition, mainAxisPosition))) {
          return false;
        }
      }

      // Mirror paint's clip-and-translate trick. When a node is animating
      // and its visible extent is smaller than its intrinsic box, paint
      // draws the child shifted up by (height - extent) so the bottom slice
      // peeks through the clipped visible strip. Hit tests must apply the
      // same Y adjustment or taps on the visible slice would route to the
      // clipped-away top of the child box.
      final yAdjust =
          (controller.isAnimatingNid(nid) && nodeExtent < child.size.height)
          ? (child.size.height - nodeExtent)
          : 0.0;

      return result.addWithAxisOffset(
        paintOffset: Offset(paintedCrossOffset, paintedMainOffset),
        mainAxisOffset: paintedMainOffset,
        crossAxisOffset: paintedCrossOffset,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
        hitTest:
            (
              SliverHitTestResult result, {
              required double mainAxisPosition,
              required double crossAxisPosition,
            }) {
              return child.hitTest(
                BoxHitTestResult.wrap(result),
                position: Offset(crossAxisPosition, mainAxisPosition + yAdjust),
              );
            },
      );
    }

    // Bounded iteration end: see paint's Pass A for the
    // derivation. Composer edge-ghost rows past the break are covered by
    // Phase 2b below.
    final hitBound = hitOffset + slideOverreach;

    debugLastHitTestIterationCount = 0;
    if (!hasSlides) {
      // Idle fast path: structural order, single loop, zero overhead on
      // the common path (paint z-order only diverges during slides).
      for (int i = startIndex; i < visibleNodes.length; i++) {
        debugLastHitTestIterationCount++;
        final nid = orderNids[i];
        if (_structuralOffsetAt(i, nid) > hitBound) break;
        if (_sticky.isSticky(nid)) continue;
        if (testRow(i)) return true;
      }
      return false;
    }

    // Slide-active path: match paint's z-order, now in THREE buckets.
    // Paint draws static rows first, then sliding rows in ASCENDING
    // |delta| (the row that moved most paints last, on top), and LAST of
    // the in-flow rows, Pass A.7 repaints the exit-ghost anchors that
    // `_computeA7Anchors` removed from Pass A. Hit priority is the
    // reverse of that order, so the A.7 anchors are tested FIRST: they
    // paint after every Pass A row, static or sliding, which puts them
    // on top of both. Then sliding rows in DESCENDING |delta|, then
    // static rows. Ties preserve paint's natural-order rule (later index
    // paints later, so tested first). Sticky rows are in none of the
    // three buckets: Pass B paints them after A.7, and Phase 1 above
    // tests them ahead of all three.
    final a7Idx = <int>[];
    final slidingIdx = <int>[];
    final staticIdx = <int>[];
    for (int i = startIndex; i < visibleNodes.length; i++) {
      debugLastHitTestIterationCount++;
      final nid = orderNids[i];
      if (_structuralOffsetAt(i, nid) > hitBound) break;
      if (_sticky.isSticky(nid)) continue;
      if (a7AnchorNids?.contains(nid) ?? false) {
        a7Idx.add(i);
        continue;
      }
      final dy = controller.getSlideDeltaNid(nid);
      final dx = hasXSlides ? controller.getSlideDeltaXNid(nid) : 0.0;
      if (dy != 0.0 || dx != 0.0) {
        slidingIdx.add(i);
      } else {
        staticIdx.add(i);
      }
    }
    slidingIdx.sort((a, b) {
      final da = controller.getSlideDeltaNid(orderNids[a]).abs();
      final db = controller.getSlideDeltaNid(orderNids[b]).abs();
      final cmp = db.compareTo(da);
      if (cmp != 0) return cmp;
      return b.compareTo(a);
    });
    for (final i in a7Idx) {
      if (testRow(i)) return true;
    }
    for (final i in slidingIdx) {
      if (testRow(i)) return true;
    }
    for (final i in staticIdx) {
      if (testRow(i)) return true;
    }

    // Phase 2b: composer edge-ghost rows paint at the live viewport edge
    // regardless of structural position, so the bounded main loop may
    // have broken before reaching them. The registry is small; test any
    // entries the main loop did not cover.
    if (_composer.hasGhosts) {
      for (final ghostKey in _composer.ghosts.activeKeys) {
        final nid = controller.nidOf(ghostKey);
        if (nid < 0) continue;
        final i = controller.visibleIndexOfNid(nid);
        if (i < 0) continue;
        // Rows inside the bounded range were already tested above.
        if (i >= startIndex && _structuralOffsetAt(i, nid) <= hitBound) {
          continue;
        }
        if (_sticky.isSticky(nid)) continue;
        if (testRow(i)) return true;
      }
    }

    return false;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // TRANSFORM
  // ══════════════════════════════════════════════════════════════════════════

  @override
  void applyPaintTransform(covariant RenderBox child, Matrix4 transform) {
    final parentData = child.parentData! as SliverTreeParentData;
    final nodeId = parentData.nodeId;

    // Resolve nid once and reuse it for sticky / animating / slide
    // checks below, three queries that all share the same key-to-nid hash.
    final nid = nodeId == null ? -1 : _controller.nidOf(nodeId as TKey);

    // Check if this child is a sticky header (O(1) lookup).
    if (nid >= 0) {
      final sticky = _sticky.infoForNid(nid);
      if (sticky != null) {
        transform.translateByDouble(sticky.indent, sticky.pinnedY, 0.0, 1.0);
        return;
      }
    }

    // Mirror paint's clip-and-translate trick. When a node is animating and
    // its visible extent is smaller than its intrinsic box, paint shifts the
    // child up by (height - extent) so the bottom slice peeks through the
    // clipped strip. The transform must include that same Y shift or callers
    // that resolve via applyPaintTransform (localToGlobal, layer composition,
    // showOnScreen, semantics) will be off by (height - extent) pixels.
    final yAdjust =
        (nid >= 0 &&
            controller.isAnimatingNid(nid) &&
            parentData.visibleExtent < child.size.height)
        ? (child.size.height - parentData.visibleExtent)
        : 0.0;

    // Include the node's current slide delta (paint-only FLIP offset) so
    // callers that resolve coordinates via applyPaintTransform, localToGlobal,
    // focus traversal, semantics, Scrollable.ensureVisible, track the
    // visually-displaced row during a slide. Skip the reads entirely when
    // no slides are in flight (idle-state fast path).
    final hasSlides = controller.hasActiveSlides;
    final hasXSlides = hasSlides && controller.hasActiveXSlides;
    final slideDelta = (hasSlides && nid >= 0)
        ? controller.getSlideDeltaNid(nid)
        : 0.0;
    final slideDeltaX = (hasXSlides && nid >= 0)
        ? controller.getSlideDeltaXNid(nid)
        : 0.0;

    final scrollOffset = constraints.scrollOffset;
    final typedNodeId = nodeId as TKey?;

    // Exit-ghost rows (the anchor-based `_phantomExitGhosts` model) paint
    // in Pass A.5 at the shared base plus the ghost's own composed delta,
    // never at `parentData.layoutOffset`. Mirror that here, gated on the
    // one exit-ghost criterion the Pass A.5 gate reads
    // ([_exitGhostIsLive]): a transform gated differently from the paint
    // it mirrors reports the row at a position nothing paints. No
    // `yAdjust`: Pass A.5 applies none. Fall through when the gate fails
    // or the base is unresolvable, so a settled ghost reports its
    // structural slot, the same fallback rule as the edge-ghost branch
    // below.
    final exitGhost = (_phantomExitGhosts == null || typedNodeId == null)
        ? null
        : _phantomExitGhosts![typedNodeId];
    if (exitGhost != null && typedNodeId != null && nid >= 0) {
      if (_exitGhostIsLive(
        ghostNid: nid,
        anchorKey: exitGhost.anchor,
        ghostDeltaX: slideDeltaX,
      )) {
        final ghostBase = _exitGhostPaintedBaseScrollSpace(
          ghostKey: typedNodeId,
          ghost: exitGhost,
        );
        if (ghostBase != null) {
          transform.translateByDouble(
            ghostBase.x + slideDeltaX,
            ghostBase.y - scrollOffset + slideDelta,
            0.0,
            1.0,
          );
          return;
        }
      }
    }

    // Edge-ghost rows paint at `composer.baseFor + slideDelta`, not at
    // `parentData.layoutOffset + slideDelta`. Substitute the live edge
    // base so framework code (`localToGlobal`, semantics, focus
    // traversal) sees the row at its actual painted position. The live
    // base re-anchors to the current viewport edge under concurrent
    // scrolling. Settled-check: if the slide is settled but lazy-prune
    // hasn't run, fall back to the structural offset so post-settlement
    // queries report the row's real (off-screen) position.
    //
    // The settled-check is FLIP-ONLY, mirroring Pass A's skip and Pass
    // A.6's gate (the PAIR rule): those read FLIP-only state, so a
    // FLIP-settled ghost under a held preview paints through standard
    // Pass A at structural plus composed, and the transform must fall
    // through to `layoutOffset` there too, or `localToGlobal` reports
    // the edge base while paint draws `baseForEdge - layoutOffset` away.
    final base = (typedNodeId == null || nid < 0)
        ? parentData.layoutOffset
        : _paintBaseOf(
            key: typedNodeId,
            nid: nid,
            layoutOffset: parentData.layoutOffset,
          );
    // `_paintRow` paints a dropped parent's row inside the box it stood
    // in, from whichever base, edge or structural, it paints from; the
    // transform reports it there too.
    final rowDelta = (_droppedAnchors == null || nid < 0)
        ? slideDelta
        : _droppedAnchorDelta(
            nid: nid,
            structuralTop: base,
            slideDelta: slideDelta,
            visibleExtent: parentData.visibleExtent,
          );
    transform.translateByDouble(
      parentData.indent + slideDeltaX,
      base - scrollOffset - yAdjust + rowDelta,
      0.0,
      1.0,
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CHILD POSITION QUERIES
  // ══════════════════════════════════════════════════════════════════════════
  //
  // Required by Scrollable.ensureVisible / showOnScreen /
  // RenderAbstractViewport
  // .getOffsetToReveal. The base RenderSliver implementation throws.

  @override
  double childMainAxisPosition(covariant RenderBox child) {
    final parentData = child.parentData! as SliverTreeParentData;
    final nodeId = parentData.nodeId;
    if (nodeId != null) {
      final sticky = _sticky.infoForNid(_controller.nidOf(nodeId as TKey));
      if (sticky != null) return sticky.pinnedY;
    }
    return parentData.layoutOffset - constraints.scrollOffset;
  }

  @override
  double childCrossAxisPosition(covariant RenderBox child) {
    return (child.parentData! as SliverTreeParentData).indent;
  }

  @override
  double? childScrollOffset(covariant RenderObject child) {
    return (child.parentData! as SliverTreeParentData).layoutOffset;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DEBUG
  // ══════════════════════════════════════════════════════════════════════════

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty('controller', controller));
    properties.add(IntProperty('childCount', _children.length));
  }
}

/// Test-only reads of [RenderSliverTree] state. The barrel shows only
/// [RenderSliverTree] from this library, so app code cannot name it.
extension RenderSliverTreeTestSeams<TKey, TData>
    on RenderSliverTree<TKey, TData> {
  /// The rows the painted-bottom pass read in the last layout: 0 when no
  /// FLIP entry, exit record or edge ghost existed, otherwise each entry,
  /// each exit record and each row its walk back from the paint region's
  /// end passed.
  @visibleForTesting
  int get debugLastPaintedBottomVisitCount {
    return _debugPaintedBottomVisits;
  }
}
