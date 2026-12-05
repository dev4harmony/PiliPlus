import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 页面被顶层不透明路由覆盖时，把 [child]（封面图等大图）从树上摘掉、
/// 只显示 [placeholder]，让已解码的图片（`ui.Image` / GPU 纹理）能被回收；
/// 页面重新可见时自动挂回 [child]。
///
/// 依赖 Flutter 的既有行为：`Overlay` 会把被不透明路由盖住的 route 的
/// `TickerMode` 置为 disabled。使用这个信号不需要额外的 NavigatorObserver，
/// 也不会误伤盖在上面的新页面（新页面的 TickerMode 仍是 enabled）。
///
/// 释放原理：卸载 [child] 后，`_ImageState` 摘掉 listener 并释放自己的
/// keepAlive 句柄，但 `ImageCache` 的缓存条目（`_cache` 里的 keepAlive
/// 条目，受 maximumSizeBytes LRU 约束）还持有一个 completer 句柄，解码图
/// 不会释放；所以在卸载后的那一帧清一次缓存，条目句柄释放后
/// `ImageStreamCompleter._maybeDispose` 才会真正 dispose 解码图。
/// 这里用全局 [ImageCache.clear] 而不是按 key evict：封面的 cache key
/// 经 cached_network_image_ce 内部 ResizeImage 包装、依赖 MediaQuery
/// 尺寸，在 widget 侧无法可靠枚举；而仍被上层页面显示的 live 图片
/// clear 不会动它们，代价只是其余条目返回时走一次磁盘重解码。
class RouteCoverGate extends StatefulWidget {
  const RouteCoverGate({
    super.key,
    required this.child,
    required this.placeholder,
  });

  final Widget child;
  final Widget placeholder;

  @override
  State<RouteCoverGate> createState() => _RouteCoverGateState();
}

class _RouteCoverGateState extends State<RouteCoverGate> {
  bool _covered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode.valuesOf 建立依赖后，覆盖状态变化会再次触发本方法
    final covered = !TickerMode.valuesOf(context).enabled;
    if (covered == _covered) {
      return;
    }
    _covered = covered;
    if (covered) {
      // 等这一帧结束：child 已卸载、_ImageState 的 listener 与句柄已释放，
      // 此时清缓存才把缓存条目持有的最后一个 completer 句柄放掉，
      // 解码图随之 dispose。同一次覆盖多个 Gate 只清一次。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_covered) {
          return;
        }
        if (_RouteCoverGateState._purgedThisFrame) {
          return;
        }
        _RouteCoverGateState._purgedThisFrame = true;
        scheduleMicrotask(() {
          _RouteCoverGateState._purgedThisFrame = false;
        });
        final imageCache = PaintingBinding.instance.imageCache;
        if (kDebugMode) {
          debugPrint(
            'RouteCoverGate: 页面被覆盖，清图片缓存 '
            '${imageCache.currentSizeBytes >> 10} KB, '
            'live=${imageCache.liveImageCount}',
          );
        }
        imageCache.clear();
      });
    }
  }

  /// 同一帧内去重：一页几十个 Gate 各自调度 postFrame，只有第一个真正
  /// 执行 clear。微任务里复位，保证下一次覆盖仍然生效。
  static bool _purgedThisFrame = false;

  @override
  Widget build(BuildContext context) {
    return _covered ? widget.placeholder : widget.child;
  }
}
