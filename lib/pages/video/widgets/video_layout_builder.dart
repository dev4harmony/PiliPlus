/*
 * This file is part of PiliPlus
 *
 * PiliPlus is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * PiliPlus is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with PiliPlus.  If not, see <https://www.gnu.org/licenses/>.
 */

// ignore_for_file: library_private_types_in_public_api

import 'package:PiliPlus/pages/video/widgets/video_layout_constraints.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/rendering.dart'
    show
        DiagnosticsDebugCreator,
        RenderObjectWithChildMixin,
        RenderObjectWithLayoutCallbackMixin,
        BoxHitTestResult,
        Constraints,
        LayoutCallback;
import 'package:flutter/widgets.dart';

class VideoLayoutBuilder extends RenderObjectWidget {
  const VideoLayoutBuilder({
    super.key,
    required this.theme,
    required this.isVertical,
    required this.horizontalScreen,
    required this.padding,
    required this.builder,
  });

  final int theme;
  final bool isVertical;
  final bool horizontalScreen;
  final EdgeInsets padding;

  final Widget Function(BuildContext context, VideoLayoutConstraints layoutInfo)
  builder;

  bool updateShouldRebuild(covariant VideoLayoutBuilder oldWidget) => true;

  @override
  RenderObjectElement createElement() => _VideoLayoutBuilderElement(this);

  @override
  _RenderVideoLayoutBuilder createRenderObject(BuildContext context) =>
      _RenderVideoLayoutBuilder(
        theme: theme,
        padding: padding,
        isVertical: isVertical,
        horizontalScreen: horizontalScreen,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderVideoLayoutBuilder renderObject,
  ) {
    renderObject
      ..theme = theme
      ..padding = padding
      ..isVertical = isVertical
      ..horizontalScreen = horizontalScreen;
  }
}

class _VideoLayoutBuilderElement extends RenderObjectElement {
  _VideoLayoutBuilderElement(VideoLayoutBuilder super.widget);

  @override
  _RenderVideoLayoutBuilder get renderObject =>
      super.renderObject as _RenderVideoLayoutBuilder;

  Element? _child;

  // 不覆写 buildScope（等价于上游 layout_builder.patch）：
  // 保持子树沿用父级 BuildScope，避免 _rebuildWithConstraints 同布局早退时
  // 阻断子树内 Obx / setState / 图片解码回调的正常重建。

  @override
  void visitChildren(ElementVisitor visitor) {
    if (_child != null) {
      visitor(_child!);
    }
  }

  @override
  void forgetChild(Element child) {
    assert(child == _child);
    _child = null;
    super.forgetChild(child);
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    renderObject._updateCallback(_rebuildWithConstraints);
  }

  @override
  void update(VideoLayoutBuilder newWidget) {
    assert(widget != newWidget);
    final oldWidget = widget as VideoLayoutBuilder;
    super.update(newWidget);
    assert(widget == newWidget);

    renderObject._updateCallback(_rebuildWithConstraints);
    if (newWidget.updateShouldRebuild(oldWidget)) {
      _needsBuild = true;
      renderObject.scheduleLayoutCallback();
    }
  }

  @override
  void markNeedsBuild() {
    renderObject.scheduleLayoutCallback();
    _needsBuild = true;
  }

  @override
  void performRebuild() {
    renderObject.scheduleLayoutCallback();
    _needsBuild = true;
    super.performRebuild();
  }

  @override
  void unmount() {
    renderObject._callback = null;
    super.unmount();
  }

  static bool _isSameLayout(
    VideoLayoutConstraints? lastLayoutInfo,
    VideoLayoutConstraints layoutInfo,
  ) {
    return lastLayoutInfo != null &&
        lastLayoutInfo.theme == layoutInfo.theme &&
        lastLayoutInfo.padding == layoutInfo.padding &&
        lastLayoutInfo.layoutType == layoutInfo.layoutType &&
        lastLayoutInfo.isVertical == layoutInfo.isVertical &&
        (lastLayoutInfo.maxHeight >= lastLayoutInfo.maxWidth) ==
            (layoutInfo.maxHeight >= layoutInfo.maxWidth);
  }

  VideoLayoutConstraints? _lastLayoutInfo;
  VideoLayoutConstraints? _previousLayoutInfo;
  bool _needsBuild = true;

  void _rebuildWithConstraints(Constraints _) {
    final layoutInfo = renderObject.layoutInfo;
    if (_isSameLayout(_lastLayoutInfo, layoutInfo)) {
      return;
    }
    _lastLayoutInfo = layoutInfo;

    @pragma('vm:notify-debugger-on-exception')
    void updateChildCallback() {
      Widget built;
      try {
        assert(layoutInfo == renderObject.layoutInfo);
        built = (widget as VideoLayoutBuilder).builder(this, layoutInfo);
        debugWidgetBuilderValue(widget, built);
      } catch (e, stack) {
        final details = FlutterErrorDetails(
          exception: e,
          stack: stack,
          library: 'widgets library',
          context: ErrorDescription('building $widget'),
          informationCollector: () => <DiagnosticsNode>[
            if (kDebugMode) DiagnosticsDebugCreator(DebugCreator(this)),
          ],
        );
        FlutterError.reportError(details);
        built = ErrorWidget.builder(details);
      }
      try {
        _child = updateChild(_child, built, null);
        assert(_child != null);
      } catch (e, stack) {
        final details = FlutterErrorDetails(
          exception: e,
          stack: stack,
          library: 'widgets library',
          context: ErrorDescription('building $widget'),
          informationCollector: () => <DiagnosticsNode>[
            if (kDebugMode) DiagnosticsDebugCreator(DebugCreator(this)),
          ],
        );
        FlutterError.reportError(details);
        built = ErrorWidget.builder(details);
        _child = updateChild(null, built, slot);
      } finally {
        _needsBuild = false;
        _previousLayoutInfo = layoutInfo;
      }
    }

    final VoidCallback? callback =
        _needsBuild || (layoutInfo != _previousLayoutInfo)
        ? updateChildCallback
        : null;
    owner!.buildScope(this, callback);
  }

  @override
  void insertRenderObjectChild(RenderObject child, Object? slot) {
    final RenderObjectWithChildMixin<RenderObject> renderObject =
        this.renderObject;
    assert(slot == null);
    assert(renderObject.debugValidateChild(child));
    renderObject.child = child;
    assert(renderObject == this.renderObject);
  }

  @override
  void moveRenderObjectChild(
    RenderObject child,
    Object? oldSlot,
    Object? newSlot,
  ) {
    assert(false);
  }

  @override
  void removeRenderObjectChild(RenderObject child, Object? slot) {
    assert(renderObject.child == child);
    renderObject.child = null;
  }
}

class _RenderVideoLayoutBuilder extends RenderBox
    with
        RenderObjectWithChildMixin<RenderBox>,
        RenderObjectWithLayoutCallbackMixin {
  _RenderVideoLayoutBuilder({
    required this._theme,
    required this._isVertical,
    required this._horizontalScreen,
    required this._padding,
  });

  LayoutCallback<BoxConstraints>? _callback;

  void _updateCallback(LayoutCallback<BoxConstraints>? value) {
    if (value == _callback) {
      return;
    }
    _callback = value;
    scheduleLayoutCallback();
  }

  @override
  void layoutCallback() {
    if (_callback != null) {
      _callback!(constraints);
    }
  }

  int _theme;
  set theme(int value) {
    if (_theme == value) return;
    _theme = value;
    markNeedsLayout();
  }

  bool _isVertical;
  set isVertical(bool value) {
    if (_isVertical == value) return;
    _isVertical = value;
    markNeedsLayout();
  }

  bool _horizontalScreen;
  set horizontalScreen(bool value) {
    if (_horizontalScreen == value) return;
    _horizontalScreen = value;
    markNeedsLayout();
  }

  EdgeInsets _padding;
  set padding(EdgeInsets value) {
    if (_padding == value) return;
    _padding = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    layoutInfo = VideoLayoutConstraints.tightFor(
      theme: _theme,
      padding: _padding,
      isVertical: _isVertical,
      layoutType: defineVideoLayoutType(
        constraints,
        horizontalScreen: _horizontalScreen,
        isVertical: _isVertical,
      ),
      width: constraints.maxWidth,
      height: constraints.maxHeight,
    );
    runLayoutCallback();
    child!.layout(constraints);
    size = constraints.biggest;
  }

  late VideoLayoutConstraints layoutInfo;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return child!.hitTest(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    context.paintChild(child!, offset);
  }
}
