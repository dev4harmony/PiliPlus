import 'package:flutter/gestures.dart'
    show
        ScaleGestureRecognizer,
        RecognizerCallback,
        GestureRecognizer,
        GestureDisposition,
        Offset,
        PointerCancelEvent,
        PointerDownEvent,
        PointerEvent,
        PointerMoveEvent,
        PointerUpEvent;

mixin PlayerGestureMixin on GestureRecognizer {
  bool isPosAllowed = true;

  @override
  T? invokeCallback<T>(
    String name,
    RecognizerCallback<T> callback, {
    String Function()? debugReport,
  }) {
    if (!isPosAllowed) return null;
    return super.invokeCallback(name, callback, debugReport: debugReport);
  }
}

class PlayerScaleGestureRecognizer extends ScaleGestureRecognizer
    with PlayerGestureMixin {
  PlayerScaleGestureRecognizer({
    super.debugOwner,
    super.supportedDevices,
    super.allowedButtonsFilter,
    super.dragStartBehavior,
    super.trackpadScrollCausesScale,
    super.trackpadScrollToScaleFactor,
  });

  // 竖向张合时焦点几乎不动，ScaleGestureRecognizer 默认要等 spanSlop(18) 才 accept，
  // 而外层 NestedScrollView 在鸿蒙 touchSlop=8 下纵向移 8px 就会抢走手势；
  // 但若在 PointerDownEvent 直接 resolve(accepted)，又会瞬间淘汰
  // TwoFingerDoubleTapGestureRecognizer（双指双击开关弹幕）。
  // 因此改为在双指移动阶段抢先仲裁：任一触点纵向位移达到 7px（< 8px）或双指间距变化
  // 达到 12px 时再 accept，兼顾双指双击与竖向双指缩放。
  static const double _kVerticalSlop = 7.0;
  static const double _kSpanSlop = 12.0;

  final Map<int, Offset> _initialPositions = <int, Offset>{};
  final Map<int, Offset> _currentPositions = <int, Offset>{};
  double? _initialTwoFingerSpan;
  bool _accepted = false;

  double? _computeTwoFingerSpan() {
    if (_currentPositions.length < 2) return null;
    final it = _currentPositions.values.iterator..moveNext();
    final a = it.current;
    it.moveNext();
    final b = it.current;
    return (a - b).distance;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerDownEvent) {
      _initialPositions[event.pointer] = event.position;
      _currentPositions[event.pointer] = event.position;
      if (_currentPositions.length >= 2) {
        _initialTwoFingerSpan ??= _computeTwoFingerSpan();
      }
    } else if (event is PointerMoveEvent) {
      if (_currentPositions.containsKey(event.pointer)) {
        _currentPositions[event.pointer] = event.position;
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _initialPositions.remove(event.pointer);
      _currentPositions.remove(event.pointer);
      if (_currentPositions.length < 2) {
        _initialTwoFingerSpan = null;
      }
    }

    super.handleEvent(event);

    if (!_accepted && event is PointerMoveEvent && pointerCount >= 2) {
      final initial = _initialPositions[event.pointer];
      final verticalExceeded =
          initial != null &&
          (event.position.dy - initial.dy).abs() >= _kVerticalSlop;
      final currentSpan = _computeTwoFingerSpan();
      final spanExceeded =
          _initialTwoFingerSpan != null &&
          currentSpan != null &&
          (currentSpan - _initialTwoFingerSpan!).abs() >= _kSpanSlop;
      if (verticalExceeded || spanExceeded) {
        resolve(GestureDisposition.accepted);
      }
    }
  }

  @override
  void acceptGesture(int pointer) {
    _accepted = true;
    super.acceptGesture(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    _initialPositions.remove(pointer);
    _currentPositions.remove(pointer);
    if (_currentPositions.length < 2) {
      _initialTwoFingerSpan = null;
    }
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _initialPositions.clear();
    _currentPositions.clear();
    _initialTwoFingerSpan = null;
    _accepted = false;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    _initialPositions.clear();
    _currentPositions.clear();
    _initialTwoFingerSpan = null;
    _accepted = false;
    super.dispose();
  }
}
