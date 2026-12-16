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

/// Every child [sliver] paints with the part of it inside the viewport, in
/// sliver paint space and paint order, leaving out the children painted
/// wholly outside it.
List<({RenderObject child, Rect visible})> _visiblePaints(RenderSliver sliver) {
  final viewport =
      Offset.zero &
      Size(
        sliver.constraints.crossAxisExtent,
        sliver.constraints.remainingPaintExtent,
      );
  final recorder = _ClipRecorder(ContainerLayer(), viewport);
  sliver.paint(recorder, Offset.zero);
  final visiblePaints = <({RenderObject child, Rect visible})>[];
  for (final painted in recorder.painted) {
    final visible = painted.rect.intersect(painted.clip).intersect(viewport);
    if (visible.width <= 0 || visible.height <= 0) {
      continue;
    }
    visiblePaints.add((child: painted.child, visible: visible));
  }
  return visiblePaints;
}

/// The part of [row], a child of [sliver], that [sliver] paints inside the
/// viewport, in sliver paint space, or null when none of it is. When the
/// row is painted more than once, the largest visible part.
Rect? visiblePaintedRect(RenderSliver sliver, RenderBox row) {
  Rect? best;
  for (final paint in _visiblePaints(sliver)) {
    if (!identical(paint.child, row)) {
      continue;
    }
    if (best == null || paint.visible.height > best.height) {
      best = paint.visible;
    }
  }
  return best;
}

/// One entry per time [sliver] paints [row], in paint order: `box` is the
/// row's box in sliver paint space, and `painted` is that box intersected
/// with every clip pushed around it, or null when nothing of it is left.
/// Unlike [visiblePaintedRect] it leaves the viewport out.
List<({Rect box, Rect? painted})> rowPaints(RenderSliver sliver, RenderBox row) {
  final recorder = _ClipRecorder(
    ContainerLayer(),
    Offset.zero &
        Size(
          sliver.constraints.crossAxisExtent,
          sliver.constraints.remainingPaintExtent,
        ),
  );
  sliver.paint(recorder, Offset.zero);
  return [
    for (final paint in recorder.painted)
      if (identical(paint.child, row)) (box: paint.rect, painted: _clipped(paint)),
  ];
}

/// The painted part of every child [sliver] paints, in sliver paint space
/// and paint order, with the viewport left out, null for a child whose
/// clips leave nothing of it.
List<({RenderObject child, Rect box, Rect? painted})> allRowPaints(
  RenderSliver sliver,
) {
  final recorder = _ClipRecorder(
    ContainerLayer(),
    Offset.zero &
        Size(
          sliver.constraints.crossAxisExtent,
          sliver.constraints.remainingPaintExtent,
        ),
  );
  sliver.paint(recorder, Offset.zero);
  return [
    for (final paint in recorder.painted)
      (child: paint.child, box: paint.rect, painted: _clipped(paint)),
  ];
}

Rect? _clipped(({RenderObject child, Rect rect, Rect clip}) paint) {
  final painted = paint.rect.intersect(paint.clip);
  if (painted.width <= 0 || painted.height <= 0) {
    return null;
  }
  return painted;
}

/// The vertical bands of [sliver]'s paint region, `[0, paintExtent)` in
/// sliver paint space, that no painted child covers, as `(top, bottom)`
/// pairs in ascending order. Empty when the painted children cover the
/// whole region.
List<(double, double)> unpaintedBands(RenderSliver sliver) {
  final visible = [for (final paint in _visiblePaints(sliver)) paint.visible]
    ..sort((a, b) {
      return a.top.compareTo(b.top);
    });
  final end = sliver.geometry!.paintExtent;
  final bands = <(double, double)>[];
  var covered = 0.0;
  for (final rect in visible) {
    if (rect.top > covered) {
      bands.add((covered, rect.top));
    }
    if (rect.bottom > covered) {
      covered = rect.bottom;
    }
  }
  if (covered < end) {
    bands.add((covered, end));
  }
  return bands;
}
