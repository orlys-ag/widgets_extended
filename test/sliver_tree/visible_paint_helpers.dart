/// Measures what a sliver actually shows of one of its rows: the row's box
/// intersected with every clip pushed around it and with the viewport, so a
/// row clipped to an animated extent or by an anchor reads as what is
/// visible, not as its box.
library;

import 'package:flutter/rendering.dart';

/// Records each painted child's rect with the intersection of every clip
/// pushed around it.
class _ClipRecorder extends PaintingContext {
  _ClipRecorder(super.containerLayer, super.estimatedBounds);

  final List<({RenderObject child, Rect rect, Rect clip})> painted = [];
  Rect _clip = const Rect.fromLTWH(-100000, -100000, 200000, 200000);

  @override
  ClipRectLayer? pushClipRect(
    bool needsCompositing,
    Offset offset,
    Rect clipRect,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.hardEdge,
    ClipRectLayer? oldLayer,
  }) {
    final previous = _clip;
    _clip = previous.intersect(clipRect.shift(offset));
    painter(this, offset);
    _clip = previous;
    return null;
  }

  @override
  void paintChild(RenderObject child, Offset offset) {
    final size = child is RenderBox ? child.size : Size.zero;
    painted.add((child: child, rect: offset & size, clip: _clip));
  }
}

/// The part of [row], a child of [sliver], that [sliver] paints inside the
/// viewport, in sliver paint space, or null when none of it is. When the
/// row is painted more than once, the largest visible part.
Rect? visiblePaintedRect(RenderSliver sliver, RenderBox row) {
  final viewport =
      Offset.zero &
      Size(
        sliver.constraints.crossAxisExtent,
        sliver.constraints.remainingPaintExtent,
      );
  final recorder = _ClipRecorder(ContainerLayer(), viewport);
  sliver.paint(recorder, Offset.zero);
  Rect? best;
  for (final painted in recorder.painted) {
    if (!identical(painted.child, row)) {
      continue;
    }
    final visible = painted.rect.intersect(painted.clip).intersect(viewport);
    if (visible.width <= 0 || visible.height <= 0) {
      continue;
    }
    if (best == null || visible.height > best.height) {
      best = visible;
    }
  }
  return best;
}
