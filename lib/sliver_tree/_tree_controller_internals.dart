part of 'tree_controller.dart';

/// The render layer's channel into the controller's slide engine.
///
/// Declared in a part of `tree_controller.dart`, whose barrel export shows
/// only [TreeController], so app code cannot name it. Every install here
/// resolves the reorderSlide family at the controller's one site,
/// [TreeController._resolveReorderSlide].
extension TreeControllerInternals<TKey, TData> on TreeController<TKey, TData> {
  /// Re-bases the FLIP slides of the nids in [startDeltaByNid] onto the
  /// given Y start deltas, by [SlideAnimationEngine.rebaseStartDeltas]'
  /// rules: an entry it creates runs on [duration] and [curve], each
  /// resolving to the reorderSlide family's when null, and none is created
  /// while that family is zero.
  void rebaseSlidesNid(
    Map<int, double> startDeltaByNid, {
    Duration? duration,
    Curve? curve,
  }) {
    final resolved = _resolveReorderSlide(duration: duration, curve: curve);
    _slide.rebaseStartDeltas(
      startDeltaByNid,
      duration: resolved.duration,
      curve: resolved.curve,
      structuralAnimationsDisabled: resolved.disabled,
    );
  }

  /// The sum of the current values of the extent-debt terms [host]
  /// installed, a main-axis length in sliver scroll space; 0.0 when none
  /// runs.
  double extentDebtOf(Object host) {
    return _slide.extentDebtOf(host);
  }

  /// Whether an extent-debt term [host] installed runs, including on the
  /// tick that eases it to 0.
  bool hasExtentDebtFor(Object host) {
    return _slide.hasExtentDebtFor(host);
  }

  /// Whether an extent-debt term of any host runs.
  bool get hasActiveExtentDebt {
    return _slide.hasActiveExtentDebt;
  }

  /// Adds a term of [debt] for [host], easing to 0 over [duration] on
  /// [curve], by [SlideAnimationEngine.installExtentDebt]'s rules. Nothing
  /// is added while the reorderSlide family is zero.
  void installExtentDebt(
    Object host,
    double debt, {
    required Duration duration,
    required Curve curve,
  }) {
    final resolved = _resolveReorderSlide(duration: duration, curve: curve);
    _slide.installExtentDebt(
      host,
      debt,
      duration: resolved.duration,
      curve: resolved.curve,
      structuralAnimationsDisabled: resolved.disabled,
    );
  }

  /// Drops the extent-debt terms [host] installed.
  void clearExtentDebt(Object host) {
    _slide.clearExtentDebt(host);
  }

  /// The nids the slide engine holds a FLIP entry for, with no copy. The
  /// caller must not mutate the slides while iterating it.
  Iterable<int> get activeFlipSlideNids {
    return _slide.activeNids;
  }

  /// The FLIP slides running now, or null when none runs, by
  /// [SlideAnimationEngine.capture].
  SlideCapture? captureFlipSlides() {
    return _slide.capture();
  }

  /// Calls [onAdvanced] with each nid of [capture] whose FLIP slide only
  /// the ticker has moved since, by
  /// [SlideAnimationEngine.forEachAdvancedSince].
  void forEachFlipSlideAdvancedSince(
    SlideCapture capture,
    void Function(int nid) onAdvanced,
  ) {
    _slide.forEachAdvancedSince(capture, onAdvanced);
  }

  /// The nids holding a make-room offset now, with no copy, by
  /// [ReorderPreviewEngine.heldNids]. The caller must not change the
  /// offsets while iterating it.
  Iterable<int> get heldPreviewNids {
    return _preview.heldNids;
  }

  /// The make-room preview as it stands now, by
  /// [ReorderPreviewEngine.capture].
  PreviewCapture captureHeldPreviews() {
    return _preview.capture();
  }

  /// Whether an instant change has set, removed or replaced [nid]'s
  /// make-room offset since [capture], by
  /// [ReorderPreviewEngine.isBrokenSince].
  bool heldPreviewBrokenSince(PreviewCapture capture, int nid) {
    return _preview.isBrokenSince(capture, nid);
  }

  /// Changes whenever [getEstimatedExtentNid] would answer differently for
  /// some row, by [AnimationCoordinator.estimatedExtentGeneration].
  int get estimatedExtentGeneration => _anim.estimatedExtentGeneration;

  /// The extent animations running on the rows at [indices] of the visible
  /// order now, or null when none of them animates, by
  /// [AnimationCoordinator.captureExtentSources].
  ExtentCapture? captureExtentAnimations(List<int> indices) {
    return _anim.captureExtentSources(indices, orderNidsView);
  }

  /// Calls [onRow] with each row whose extent a standalone animation
  /// governs, and the extent that animation started from, by
  /// [AnimationCoordinator.forEachStandaloneExtentStart].
  void forEachStandaloneExtentStart(
    void Function(int nid, double startExtent) onRow,
  ) {
    _anim.forEachStandaloneExtentStart(onRow);
  }

  /// Calls [onTicked], in the order of [capture], with the stage index and
  /// the extent now of each row whose extent animation only the ticker has
  /// moved since the capture, to its end included: 0 for a row its end
  /// took out of the visible order. A row whose animation a mutation has
  /// cancelled or replaced since is skipped, by
  /// [AnimationCoordinator.forEachExtentSourceTickedSince].
  void forEachExtentAnimationTickedSince(
    ExtentCapture capture,
    void Function(int index, double extent) onTicked,
  ) {
    _anim.forEachExtentSourceTickedSince(capture, (index, nid) {
      final shown = nid != null && visibleIndexOfNid(nid) >= 0;
      onTicked(index, shown ? getCurrentExtentNid(nid) : 0.0);
    });
  }
}
