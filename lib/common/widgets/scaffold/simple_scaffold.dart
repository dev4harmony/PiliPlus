import 'dart:math' as math;

import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/rendering.dart'
    show
        BoxParentData,
        BoxHitTestResult,
        ChildLayoutHelper,
        HitTestResult,
        RenderMetaData,
        RenderPadding,
        RenderProxyBox;
import 'package:flutter/scheduler.dart'
    show Ticker, TickerCallback, TickerProvider;
import 'package:material_ui/material_ui.dart';

part 'side_fab_layout.dart';

class SimpleScaffold extends StatefulWidget {
  const SimpleScaffold({
    super.key,
    this.backgroundColor,
    this.fab,
    this.appBar,
    required this.body,
    this.fabSideLocked = false,
  });

  final Color? backgroundColor;
  final Widget? fab;
  final Widget? appBar;
  final Widget body;

  /// 锁定 FAB 恒在右侧（禁用智感握姿换边），用于 fab 自带左右位移动画的页面
  final bool fabSideLocked;

  @override
  State<SimpleScaffold> createState() => _SimpleScaffoldState();
}

class _SimpleScaffoldState extends State<SimpleScaffold>
    with WidgetsBindingObserver {
  final _statusBarKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void handleStatusBarTap() {
    super.handleStatusBarTap();
    if (!_hitTestableAtOrigin()) return;
    final primaryScrollController = PrimaryScrollController.maybeOf(context);
    if (primaryScrollController?.hasClients == true) {
      primaryScrollController!.animToTop();
    }
  }

  bool _hitTestableAtOrigin() {
    final element = _statusBarKey.currentContext as Element?;
    if (element == null) return false;
    final renderObject = element.renderObject;
    if (renderObject is! RenderMetaData) return false;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      Offset.zero,
      View.of(context).viewId,
    );
    return result.path.any((entry) => entry.target == renderObject);
  }

  @override
  Widget build(BuildContext context) {
    // 判定是否为横屏状态，禁用智感握姿
    final view = View.of(context);
    FabSideController.instance.recheck(
      landscape: view.physicalSize.width > view.physicalSize.height,
    );
    return Material(
      color: widget.backgroundColor,
      child: ScaffoldLayout(
        statusBar: MetaData(
          key: _statusBarKey,
          behavior: HitTestBehavior.translucent,
          child: SizedBox(
            width: double.infinity,
            height: MediaQuery.paddingOf(context).top,
          ),
        ),
        fab: widget.fab,
        fabSideLocked: widget.fabSideLocked,
        appBar: widget.appBar,
        body: widget.body,
      ),
    );
  }
}

enum ScaffoldType { statusBar, fab, appBar, body }

class ScaffoldLayout
    extends SlottedMultiChildRenderObjectWidget<ScaffoldType, RenderBox> {
  const ScaffoldLayout({
    super.key,
    this.statusBar,
    this.fab,
    this.appBar,
    required this.body,
    this.fabSideLocked = false,
  });

  final Widget? statusBar;
  final Widget? fab;
  final Widget? appBar;
  final Widget body;
  final bool fabSideLocked;

  @override
  Iterable<ScaffoldType> get slots => ScaffoldType.values;

  @override
  Widget? childForSlot(slot) => switch (slot) {
    .statusBar => statusBar,
    .fab => fab,
    .appBar => appBar,
    .body => body,
  };

  @override
  SlottedContainerRenderObjectMixin<ScaffoldType, RenderBox> createRenderObject(
    BuildContext context,
  ) {
    return _RenderScaffoldLayout()
      ..fabSideLocked = fabSideLocked
      ..appBarMaxHeight = _resolveAppBarMaxHeight(context);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant SlottedContainerRenderObjectMixin<ScaffoldType, RenderBox>
    renderObject,
  ) {
    (renderObject as _RenderScaffoldLayout)
      ..fabSideLocked = fabSideLocked
      ..appBarMaxHeight = _resolveAppBarMaxHeight(context);
  }

  /// appBar 的高度上限，null 表示不设上限。
  ///
  /// 必须取 appBar 自己声明的 `preferredSize`，不能取整屏可用高度：AppBar 的
  /// 最外层渲染对象是 `Align(alignment: topCenter)`，而 `Align` 在高度有界时
  /// **撑满** maxHeight 而不是收缩到子节点高度。若用整屏高度作上限，
  /// `appBarHeight` 就会等于整屏高，body 被算成 `maxHeight - appBarHeight == 0`，
  /// 表现为只看到导航栏、正文整块消失。这与 Flutter 官方 `Scaffold` 的算法一致
  /// （官方也是 `preferredHeightFor(...) + topPadding` 后再交给 `ConstrainedBox`）。
  double? _resolveAppBarMaxHeight(BuildContext context) {
    final appBar = this.appBar;
    if (appBar is! PreferredSizeWidget) return null;
    final preferred = AppBar.preferredHeightFor(context, appBar.preferredSize);
    // appBar 默认 primary，自身用 SafeArea 吃掉状态栏内边距；这里把同一份
    // 内边距并入上限，否则 Align 撑满时会把 SafeArea 需要的空间挤掉。
    final double topPadding = appBar is AppBar && appBar.primary
        ? MediaQuery.paddingOf(context).top
        : 0.0;
    return preferred + topPadding;
  }
}

class _RenderScaffoldLayout extends RenderBox
    with SlottedContainerRenderObjectMixin<ScaffoldType, RenderBox> {
  RenderBox? get fab => childForSlot(.fab);
  RenderBox? get appBar => childForSlot(.appBar);
  RenderBox? get statusBar => childForSlot(.statusBar);
  RenderBox get body => childForSlot(.body)!;

  bool fabSideLocked = false;

  /// appBar 高度上限；null 时退化为仅约束宽度（依赖 appBar 自己收缩）。
  double? appBarMaxHeight;

  Offset _getOffset(RenderBox child) {
    return (child.parentData as BoxParentData).offset;
  }

  void _setOffset(RenderBox child, Offset offset) {
    (child.parentData as BoxParentData).offset = offset;
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    size = constraints.biggest;

    final statusBar = this.statusBar;
    if (statusBar != null) {
      ChildLayoutHelper.layoutChild(
        statusBar,
        BoxConstraints.tightFor(width: constraints.maxWidth),
      );
      _setOffset(statusBar, .zero);
    }

    final Offset bodyOffset;
    final BoxConstraints bodyConstraints;

    final appBar = this.appBar;
    if (appBar != null) {
      // 宽度按可用宽度固定；高度上限取 appBar 自己声明的 preferredSize（见
      // [ScaffoldLayout._resolveAppBarMaxHeight] 的说明）。
      //
      // 不能给整屏高度：AppBar 最外层 `Align` 在高度有界时会撑满 maxHeight，
      // 于是 appBarHeight 吃掉整屏，body 被压成 0 高度。
      // 也不能完全无界：AppBar 带 `bottom` 时内部用 Column + Flexible，
      // 高度无界会抛 "RenderFlex children have non-zero flex but incoming
      // height constraints are unbounded"，整页布局失败、表现为全白。
      final maxHeight = appBarMaxHeight;
      final appBarHeight = ChildLayoutHelper.layoutChild(
        appBar,
        BoxConstraints(
          minWidth: constraints.maxWidth,
          maxWidth: constraints.maxWidth,
          maxHeight: maxHeight == null
              ? double.infinity
              : math.min(maxHeight, constraints.maxHeight),
        ),
      ).height;
      _setOffset(appBar, .zero);

      bodyOffset = Offset(0, appBarHeight);
      // appBar 实际高度可能超过上限（如字体放大），body 高度不允许为负。
      bodyConstraints = BoxConstraints.tightFor(
        width: constraints.maxWidth,
        height: math.max(0.0, constraints.maxHeight - appBarHeight),
      );
    } else {
      bodyOffset = .zero;
      bodyConstraints = constraints;
    }

    final body = this.body..layout(bodyConstraints);
    _setOffset(body, bodyOffset);

    final fab = this.fab;
    if (fab != null) {
      final fabSize = ChildLayoutHelper.layoutChild(fab, constraints.loosen());
      _setOffset(fab, sideFabOffset(constraints, fabSize));
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    void doPaint(RenderBox? child) {
      if (child != null) {
        context.paintChild(child, _getOffset(child) + offset);
      }
    }

    doPaint(statusBar);
    doPaint(appBar);
    doPaint(body);
    doPaint(fab);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final type in ScaffoldType.values) {
      final child = childForSlot(type);
      if (child == null) continue;
      final bool isHit = result.addWithPaintOffset(
        offset: _getOffset(child),
        position: position,
        hitTest: (BoxHitTestResult result, Offset transformed) {
          return child.hitTest(result, position: transformed);
        },
      );
      if (isHit) {
        return true;
      }
    }
    return false;
  }
}
