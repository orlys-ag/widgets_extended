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
}
