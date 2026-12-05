/// 横向可滚动容器里的选区手势守卫。
///
/// ## 问题
///
/// SDK 的 `SelectableRegion` 在触摸设备上注册
/// `TapAndHorizontalDragGestureRecognizer`（`selectable_region.dart:691`），并设
/// `eagerVictoryOnDrag = defaultTargetPlatform != TargetPlatform.iOS`（第 714 行）：
/// 横向位移一过 touch slop 就**立刻**在竞技场里 accept。它是子节点、先拿到指针事件，
/// 阈值又与祖先 `Scrollable` 相同，所以必定先赢 ——「横向滚动容器 + SelectionArea」
/// 里手指一横就再也滚不动（实测 offset 恒为 0）。
/// SDK 注释（第 700-713 行）自己承认这个冲突，但只对 iOS 关了 eager victory；
/// 鸿蒙不在白名单里，只能由本包处理。
///
/// ## 为什么不去「抢」竞技场
///
/// 抢（更小 slop 的识别器 / 命中测试拦截 / cancelPointer）确实能让滚动恢复，
/// 但都会连带影响长按选词 —— 长按（500ms 不动）与拖动（越过 slop）在竞技场里
/// 是同一批竞争者，谁先 accept 谁就独吞。实测抢下来之后长按只能选到空格。
///
/// ## 做法：不抢，旁路驱动
///
/// 关键事实：SDK 的横向识别器赢下竞技场之后**什么都不做** —— 鸿蒙上横向拖拽的
/// `onSelectionChanged` 恒为 null，它只是白白捏着手势。
///
/// 所以完全不动竞技场，只在旁边按同一份指针事件驱动滚动：用 [Listener] 观察
/// （只看、不参与竞技场），判定为横向拖拽后把增量喂给祖先的 `ScrollPosition`。
/// 竞技场那边照旧由 SDK 赢，但赢下来也做不出选区，于是没有副作用。
///
/// ## 「没有选区时才接管」（关键）
///
/// **只有当前没有任何文字被选中时**才接管横向拖拽。原因：
///
/// - 没选区时，横向拖动的语义几乎只有一个 ——「我要横向滑动」；
/// - 已经有选区（手柄可见）时，横向拖动更可能是在拖选择手柄 / 调端点，
///   此时再插一脚会和选区操作打架。
///
/// 这样既修好了「选不了/滚不动」，又完全保住了长按选词、拖手柄、双击、三击。
///
/// 只在祖先确实横向可滚动时启用；其它场景零行为变化。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'package:material_ui/src/selection_menu.dart' show SelectionMenuSelectionCache;

/// 是否有横向可滚动的祖先。
bool hasHorizontalScrollableAncestor(BuildContext context) =>
    Scrollable.maybeOf(context, axis: Axis.horizontal) != null;

/// 见文件头说明。
class HorizontalScrollPriorityGuard extends StatefulWidget {
  /// 创建守卫。
  const HorizontalScrollPriorityGuard({
    super.key,
    required this.enabled,
    this.selectionActive,
    required this.child,
  });

  /// 是否启用（祖先横向可滚动时）。
  final bool enabled;

  /// 额外判断「当前是否已有选区」。缺省读 [SelectionMenuSelectionCache] 的实时值。
  final bool Function()? selectionActive;

  /// 被保护的子树。
  final Widget child;

  @override
  State<HorizontalScrollPriorityGuard> createState() =>
      _HorizontalScrollPriorityGuardState();
}

class _HorizontalScrollPriorityGuardState
    extends State<HorizontalScrollPriorityGuard> {
  Offset? _downPosition;
  ScrollPosition? _position;
  bool _driving = false;

  bool get _hasSelection {
    final bool Function()? read = widget.selectionActive;
    if (read != null) {
      return read();
    }
    final String? text = SelectionMenuSelectionCache.plainText;
    return text != null && text.isNotEmpty;
  }

  void _onDown(PointerDownEvent event) {
    _downPosition = event.position;
    _driving = false;
    _position = null;
  }

  void _onMove(PointerMoveEvent event) {
    if (!widget.enabled || _hasSelection) {
      return;
    }
    final Offset? down = _downPosition;
    if (down == null) {
      return;
    }
    if (!_driving) {
      final Offset delta = event.position - down;
      if (delta.distance < kTouchSlop) {
        return;
      }
      if (delta.dx.abs() <= delta.dy.abs()) {
        return;
      }
      final ScrollableState? scrollable =
          Scrollable.maybeOf(context, axis: Axis.horizontal);
      final ScrollPosition? position = scrollable?.position;
      if (position == null || !position.hasPixels) {
        return;
      }
      _position = position;
      _driving = true;
    }
    final ScrollPosition? position = _position;
    if (position == null || !position.hasPixels) {
      return;
    }
    // 手指向左拖 => 内容左移 => pixels 增大。
    final double next = (position.pixels - event.delta.dx).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (next != position.pixels) {
      position.jumpTo(next);
    }
  }

  void _onUp(PointerEvent event) {
    _downPosition = null;
    _position = null;
    _driving = false;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: widget.child,
    );
  }
}
