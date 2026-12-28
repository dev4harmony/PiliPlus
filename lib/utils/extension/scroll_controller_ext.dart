import 'package:flutter/widgets.dart'
    show ScrollController, Curves, ScrollPosition;

extension ScrollControllerExt on ScrollController {
  void animToTop() => animTo(0);

  void animTo(
    double offset, {
    Duration duration = const Duration(milliseconds: 800),
  }) {
    final positions = this.positions;
    if (positions.length != 1) return;
    positions.single.animTo(offset, duration: duration);
  }

  void jumpToTop() {
    final positions = this.positions;
    if (positions.length != 1) return;
    positions.single.jumpToTop();
  }
}

extension ScrollPositionExt on ScrollPosition {
  void animToTop() => animTo(0);

  void animTo(
    double offset, {
    Duration duration = const Duration(milliseconds: 800),
  }) {
    final maxOffset = viewportDimension * 2;
    if ((offset - pixels).abs() >= maxOffset) {
      jumpTo(offset < pixels ? offset + maxOffset : offset - maxOffset);
    }
    animateTo(
      offset,
      duration: duration,
      curve: Curves.easeOutCirc,
    );
  }

  void jumpToTop() {
    jumpTo(0);
  }
}
