import 'package:flutter/rendering.dart'
    show RenderSliverConstrainedCrossAxis, SliverHitTestResult, RenderSliver;
import 'package:material_ui/material_ui.dart';

class CenteredSliverConstrainedCrossAxis extends SingleChildRenderObjectWidget {
  const CenteredSliverConstrainedCrossAxis({
    super.key,
    this.callback,
    required this.maxExtent,
    required Widget sliver,
  }) : super(child: sliver);

  final ValueChanged<bool>? callback;
  final double maxExtent;

  @override
  CenteredRenderSliverConstrainedCrossAxis createRenderObject(
    BuildContext context,
  ) {
    return CenteredRenderSliverConstrainedCrossAxis(
      callback: callback,
      maxExtent: maxExtent,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    CenteredRenderSliverConstrainedCrossAxis renderObject,
  ) {
    renderObject
      ..callback = callback
      ..maxExtent = maxExtent;
  }
}

class CenteredRenderSliverConstrainedCrossAxis
    extends RenderSliverConstrainedCrossAxis {
  CenteredRenderSliverConstrainedCrossAxis({
    this.callback,
    required super.maxExtent,
  });

  Offset _offset = .zero;

  ValueChanged<bool>? callback;

  @override
  void performLayout() {
    super.performLayout();
    if (constraints.crossAxisExtent > maxExtent) {
      _offset = Offset((constraints.crossAxisExtent - maxExtent) / 2, 0.0);
      callback?.call(true);
    } else {
      _offset = .zero;
      callback?.call(false);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset + _offset);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    return super.hitTestChildren(
      result,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition - _offset.dx,
    );
  }

  @override
  void applyPaintTransform(RenderSliver child, Matrix4 transform) {
    if (_offset.dx != 0) {
      transform.translateByDouble(_offset.dx, 0.0, 0.0, 1.0);
    }
    super.applyPaintTransform(child, transform);
  }
}
