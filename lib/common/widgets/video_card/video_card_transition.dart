import 'dart:async' show Completer, scheduleMicrotask;

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

const double _cardRadius = 12;

const double _scrimOpacity = 0.35;

const double _horizontalAspect = 1.35;

bool _isHorizontalFlight(Size card, Size viewport) =>
    card.width >= card.height * _horizontalAspect ||
    viewport.width > viewport.height;

const double _veilFadeEnd = 0.37;

const Curve _veilFadeCurve = Interval(
  0,
  _veilFadeEnd,
  curve: Curves.easeInOut,
);

const Curve _openCurve = Cubic(0.22, 0.77, 0.08, 1.0);

const Curve _openPortraitCurve = Cubic(0.28, 0.70, 0.12, 1.0);

Curve _openCurveFor(bool horizontal) =>
    horizontal ? _openCurve : _openPortraitCurve;

const Curve _closeCurve = Cubic(0.25, 0.65, 0.35, 1.0);

/// 入场进度到此值即认为页面已就位，播放页据此开始取流（0.5 ≈ 175ms）
const double _entryContentReadyAt = 0.5;

const Duration videoPageTransitionDuration = Duration(milliseconds: 350);

const Duration videoPageReverseTransitionDuration = Duration(milliseconds: 230);

const double _paintEpsilon = 0.02;

const bool _freezePageWhileFlying = true;

/// 播放页整页快照开关：置 false 即退回实时绘制（用于二分定位闪退）
const bool _snapshotVideoPage = true;

/// 快照分辨率上限：快照是一次性全屏光栅化，成本与 dpr² 成正比，
/// 故按 min(设备 dpr, 该值) 封顶（0 = 不限制）。
/// 快照只在转场期间显示，略微降采样换来的省时很划算。
const double _snapshotMaxPixelRatio = 1.4;

/// 同时允许存在的整屏快照总数。快照很吃 GPU 表面/缓冲，
/// 连点叠加时会同时存在多个（首页 + 退场页 + 进场页），
/// 名额用完的后来者直接退化为实时绘制。
const int _maxSnapshots = 3;

int _activeSnapshots = 0;

bool _acquireSnapshotSlot() {
  if (_activeSnapshots >= _maxSnapshots) return false;
  _activeSnapshots++;
  return true;
}

void _releaseSnapshotSlot() {
  // [fix] 断言：捕捉“释放次数多于获取次数”的异常路径，便于定位名额泄漏/双释放。
  assert(_activeSnapshots > 0, 'snapshot slot released without acquire');
  if (_activeSnapshots > 0) _activeSnapshots--;
}

/// 新页面压上来时下层页面（首页）下沉的缩放幅度
const double _belowPageSinkScale = 0.07;

/// 下层页面（首页）的快照持有策略：
/// - false（默认，保持原行为）：整个播放页驻留期都持有整屏快照，返回时复用
///   同一张，返回更顺滑；代价是常驻占用一张全屏 GPU 纹理。
/// - true：仅在转场动画进行期间持有，页面就位后立即释放；更省 GPU 显存，
///   但返回时会重新栅格化一次（首页字体/布局复杂时，返回首帧可能略卡）。
const bool _snapshotOnlyWhileAnimating = false;

/// [fix] 不再直接持有 RenderBox（可能长期存活、阻止回收，甚至悬挂），
/// 改用弱引用；若渲染对象已被回收（滚走/列表重建），消费点会退化为普通进入。
typedef _PendingVideoTransition = ({Object tag, WeakReference<RenderBox> box});

_PendingVideoTransition? _pendingVideoTransition;

/// 卡片封面缩略图的 provider（按 tag 暂存）：播放页首帧复用同一条 ImageCache
/// 记录，飞行期间不必重新下载/解码。
final _cardCoverHandoffs = <Object, ImageProvider>{};

final _enteringVideoPages = <Object, Completer<bool>>{};

/// 卡片已被移出树（滚走/列表重建）时丢弃待用的矩形
void clearPendingVideoCardTransition(Object tag) {
  if (_pendingVideoTransition?.tag == tag) {
    _pendingVideoTransition = null;
  }
}

Future<bool> waitForVideoPageEntry(Object? tag) async {
  final entry = _enteringVideoPages[tag];
  if (entry == null) return true;
  return entry.future.timeout(
    const Duration(milliseconds: 1800),
    onTimeout: () => true,
  );
}

Color transitionBackgroundOf(BuildContext context) {
  Color? result;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    final Color? color = switch (widget) {
      Material(:final type, :final color)
          when type != MaterialType.transparency =>
        color ?? Theme.of(element).canvasColor,
      ColoredBox(:final color) => color,
      DecoratedBox(decoration: BoxDecoration(:final color)) => color,
      _ => null,
    };
    if (color != null && color.a == 1) {
      result = color;
      return false;
    }
    return true;
  });
  return result ?? Theme.of(context).scaffoldBackgroundColor;
}

bool hasPendingVideoCardTransition(Object tag) =>
    _pendingVideoTransition?.tag == tag;

/// 本次批量退出（「关闭全部」/「返回主页」这类一次弹多层的动作）跳过一镜到底。
bool _skipHeroOnBulkExit = false;

/// 由「返回主页 / 关闭全部」在弹栈**之前**调用。
///
/// 这类动作是同步连弹多层，而窗口状态（系统栏、安全区、方向、全屏退出）还在
/// 异步恢复（`onCloseAll` 里的 `triggerFullScreen(false)`
/// 就没被 await，且它只等 physicalSize 变竖，不等系统栏/安全区），于是首页的
/// 第一次布局用的还是过渡态 inset，而落点按实时布局量 → 飞完状态栏才回来、
/// 卡片整体位移 → 返回错位。批量退场本就有多条路由同时在动，退化没有损失。
///
/// 同一事件循环内（[Navigator.popUntil] 的连弹）都生效，随后自动复位。
void skipVideoPageTransitionOnBulkExit() {
  _skipHeroOnBulkExit = true;
  scheduleMicrotask(() => _skipHeroOnBulkExit = false);
}

/// 该 tag 的播放页是否仍在世（含正在退场）。
///
/// 用来避免"刚返回又立刻进入同一张卡片"时新页面复用同一个 GetX 控制器：
/// 旧路由 dispose 会按 key 删掉该控制器，新页面便会拿到已关闭的实例。
bool isVideoPageTransitionActive(Object tag) =>
    _enteringVideoPages.containsKey(tag);

/// 卡片子树里封面正在使用的 provider（占位图是 AssetImage，会被过滤掉）
ImageProvider? _cardCoverProviderOf(BuildContext context) {
  ImageProvider? result;
  void visit(Element element) {
    if (result != null) return;
    if (element.widget case Image(:final image)) {
      if ((image is ResizeImage ? image.imageProvider : image)
          is CachedNetworkImageProvider) {
        result = image;
        return;
      }
    }
    element.visitChildElements(visit);
  }

  visit(context as Element);
  return result;
}

/// 由卡片在 `onTap` 里调用，记录本次点击的卡片矩形
void prepareVideoCardTransition(Object tag, BuildContext context) {
  final box = context.findRenderObject();
  if (box is RenderBox && box.hasSize) {
    // [fix] 弱引用保存：避免全局静态变量长期持有 RenderBox、阻止其回收。
    _pendingVideoTransition = (tag: tag, box: WeakReference(box));
    // 顺带记下卡片封面的 provider，供播放页首帧占位复用（只留最近几次）
    if (_cardCoverProviderOf(context) case final cover?) {
      _cardCoverHandoffs[tag] = cover;
      if (_cardCoverHandoffs.length > 8) {
        _cardCoverHandoffs.remove(_cardCoverHandoffs.keys.first);
      }
    }
  }
}

/// 用自定义转场推入 `/videoV`；页面构造器取路由表，避免 utils 反向依赖 pages
Future<void>? pushVideoPageTransition({
  required Map arguments,
  bool off = false,
}) {
  final navigator = Get.key.currentState;
  final builder = Get.routeTree.matchRoute('/videoV').route?.page;
  if (navigator == null || builder == null) return null;
  final route = VideoPageTransitionRoute<void>(
    settings: RouteSettings(name: '/videoV', arguments: arguments),
    builder: (_) => builder(),
  );
  return off
      ? navigator.pushReplacement<void, void>(route)
      : navigator.push<void>(route);
}

/// 播放页封面的首帧占位：命中本 tag 的卡片缩略图时先画它，
/// 大图就绪后由 NetworkImgLayer 的占位机制替换（同 Fit/对齐，只是变清晰）。
class VideoCardCoverPlaceholder extends StatelessWidget {
  const VideoCardCoverPlaceholder({
    super.key,
    required this.tag,
    required this.child,
  });

  final Object? tag;

  /// 缩略图不可用时退回原来的加载占位
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final provider = _cardCoverHandoffs[tag];
    if (provider == null) return child;
    return SizedBox.expand(
      child: Image(
        image: provider,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
        colorBlendMode: NetworkImgLayer.reduce ? BlendMode.modulate : null,
        color: NetworkImgLayer.reduce ? NetworkImgLayer.reduceLuxColor : null,
        frameBuilder: (context, image, frame, _) =>
            frame == null ? child : image,
        errorBuilder: (_, _, _) => child,
      ),
    );
  }
}

class VideoPageTransitionRoute<T> extends GetPageRoute<T> {
  VideoPageTransitionRoute({required WidgetBuilder builder, super.settings})
    : super(page: () => Builder(builder: builder));

  bool _gestureCommitted = false;
  AnimationStatusListener? _gestureCompletion;
  final _entryReady = Completer<bool>();
  Object? get _entryTag => (settings.arguments as Map?)?['heroTag'];

  @override
  void install() {
    super.install();
    if (_entryTag case final tag?) {
      // [fix] 同一 tag 若已有上一个等待者（快速返回后立刻重入同一张卡片），
      // 先把它完成，避免其 future 悬空、Completer 无法回收。
      final previous = _enteringVideoPages[tag];
      if (previous != null && !previous.isCompleted) {
        previous.complete(true);
      }
      _enteringVideoPages[tag] = _entryReady;
    }
    controller
      ?..addStatusListener(_entryStatus)
      ..addListener(_entryProgress);
  }

  void _entryProgress() {
    final animationController = controller;
    if (animationController?.status == AnimationStatus.forward &&
        animationController!.value >= _entryContentReadyAt) {
      _finishEntry(true);
    }
  }

  void _entryStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finishEntry(true);
  }

  void _finishEntry(bool entered) {
    if (!_entryReady.isCompleted) _entryReady.complete(entered);
  }

  @override
  bool didPop(T? result) {
    // 批量退出必须在动画开始前定死，不能像窗口尺寸变化那样在 build 里中途置位：
    // buildTransitions 每个动画 tick 都会重跑（ListenableBuilder），飞行中途切换
    // 会让默认转场叠在页面自己算的矩阵上。
    if (_skipHeroOnBulkExit) heroDisabled = true;
    final popped = super.didPop(result);
    if (popped) _finishEntry(false);
    return popped;
  }

  @override
  void handleStartBackGesture({double progress = 0.0}) {
    _gestureCommitted = false;
    super.handleStartBackGesture(progress: progress);
  }

  @override
  void handleCommitBackGesture() {
    if (_gestureCommitted || !popGestureInProgress) return;
    _gestureCommitted = true;
    final owner = navigator;
    if (isCurrent) owner?.pop();
    final animationController = controller;
    void finish() {
      if (_gestureCompletion case final listener?) {
        animationController?.removeStatusListener(listener);
        _gestureCompletion = null;
      }
      if (owner?.userGestureInProgress == true) owner!.didStopUserGesture();
    }

    if (animationController?.isAnimating ?? false) {
      _gestureCompletion = (status) {
        if (status == AnimationStatus.dismissed ||
            status == AnimationStatus.completed) {
          finish();
        }
      };
      animationController!.addStatusListener(_gestureCompletion!);
    } else {
      finish();
    }
  }

  @override
  void dispose() {
    _finishEntry(false);
    controller
      ?..removeStatusListener(_entryStatus)
      ..removeListener(_entryProgress);
    if (identical(_enteringVideoPages[_entryTag], _entryReady)) {
      _enteringVideoPages.remove(_entryTag);
    }
    if (_gestureCompletion case final listener?) {
      controller?.removeStatusListener(listener);
    }
    super.dispose();
  }

  @override
  Duration get transitionDuration => videoPageTransitionDuration;

  @override
  Duration get reverseTransitionDuration => videoPageReverseTransitionDuration;

  /// 返回时窗口尺寸变了（旋转/折叠/分屏/小窗）：放弃一镜到底，
  /// 播放页改走默认的页面切换动画，下层也不再缩放
  bool heroDisabled = false;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => _sinkBelowPage;

  /// 接管下层路由（首页）的出场过渡：带曲线地小幅缩小 = 下沉，反向即浮起。
  /// 注意用 [secondaryAnimation]（被本路由驱动），不是下层自己的 [animation]。
  Widget? _sinkBelowPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    if (child == null) return null;
    // 下层也是播放页（退场中又被点开新页面）时不加下沉：否则正在退场的
    // 播放页会被多套一层整屏快照 + 缩放
    if (ModalRoute.of(context)?.settings.name == '/videoV') return child;
    return _BelowPageSink(
      route: this,
      animation: secondaryAnimation,
      allowSnapshotting: allowSnapshotting,
      child: child,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => heroDisabled
      ? super.buildTransitions(context, animation, secondaryAnimation, child)
      : child;
}

/// 用受限于 [_snapshotMaxPixelRatio] 的像素比包一层快照。
///
/// 只改快照自身的栅格化 dpr，子树再还原成设备的真实 dpr
/// （否则会影响取图尺寸等）。
Widget _cappedSnapshot(
  BuildContext context,
  SnapshotController controller,
  Widget child,
) {
  final mediaQuery = MediaQuery.of(context);
  final dpr = mediaQuery.devicePixelRatio;
  final ratio = _snapshotMaxPixelRatio > 0 && dpr > _snapshotMaxPixelRatio
      ? _snapshotMaxPixelRatio
      : dpr;
  return MediaQuery(
    data: mediaQuery.copyWith(devicePixelRatio: ratio),
    child: SnapshotWidget(
      controller: controller,
      mode: SnapshotMode.permissive,
      autoresize: true,
      child: MediaQuery(data: mediaQuery, child: child),
    ),
  );
}

/// 下层页面（首页）的下沉 / 浮起。
///
/// 页面在飞行期间被 TickerMode 冻结、内容几乎不变，所以整页只栅格化一次：
/// 进入时生成，退出时直接复用，退场动画结束后随本 widget 一起释放。
///
/// 例外：窗口几何（旋转 / 折叠 / 分屏 / 安全区）变化时，被覆盖的首页会
/// rebuild 但要等返回首帧才重新布局，旧光栅与那时的真实布局不再一致，
/// 必须作废重抓，见 [_BelowPageSinkState.didChangeDependencies]。
class _BelowPageSink extends StatefulWidget {
  const _BelowPageSink({
    required this.route,
    required this.animation,
    required this.allowSnapshotting,
    required this.child,
  });

  /// 用于读取 [VideoPageTransitionRoute.heroDisabled]（放弃一镜到底时不再缩放）
  final VideoPageTransitionRoute route;

  final Animation<double> animation;
  final bool allowSnapshotting;
  final Widget child;

  @override
  State<_BelowPageSink> createState() => _BelowPageSinkState();
}

class _BelowPageSinkState extends State<_BelowPageSink> {
  final SnapshotController _controller = SnapshotController();
  bool _slotHeld = false;
  bool _snapshotOn = false;

  /// 抓光栅时（或最近一次依赖变化时）的窗口几何，用来判断首页是否已经
  /// “不是当初那张快照”了。
  ///
  /// 首页在播放页驻留期间处于 offstage，只 rebuild、不布局（Overlay 会跳过
  /// offstage entry 的 layout），要等返回首帧才按当前窗口重新布局。所以旋屏、
  /// 折叠、分屏、鸿蒙异步上报的状态栏安全区（viewPadding）一旦变化，那张
  /// 进场时抓的整屏快照就和返回时的真实布局对不上了：返回落点是按实时布局
  /// 量的（[_VideoPageHeroTargetState._liveSourceRect]），画面里的卡片却还是
  /// 旧位置 → hero 飞回时错位。故几何一变就作废光栅，让它按返回首帧的新布局
  /// 重新抓一张。
  Size? _rasterSize;
  EdgeInsets? _rasterPadding;
  EdgeInsets? _rasterViewPadding;
  TextScaler? _rasterTextScaler;

  @override
  void initState() {
    super.initState();
    // [fix] 快照名额改为“按需持有 + 与 allowSnapshotting 联动”：
    // 原实现无条件 acquire，即使 allowSnapshotting=false 也会白占一个名额；
    // 现在不满足条件即释放，且 _snapshotOnlyWhileAnimating 打开时，页面就位
    // 后立即释放整屏快照（更省 GPU 显存）。
    _syncSnapshotting();
    widget.animation.addStatusListener(_onAnimationStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 在这里读 MediaQuery 才能登记依赖：快照的 dpr 封装在 _cappedSnapshot 里
    // 用的是 AnimatedBuilder 的 context，依赖不会挂到本 State 上。
    final mediaQuery = MediaQuery.of(context);
    final size = mediaQuery.size;
    final padding = mediaQuery.padding;
    final viewPadding = mediaQuery.viewPadding;
    final textScaler = mediaQuery.textScaler;
    if (_rasterSize == size &&
        _rasterPadding == padding &&
        _rasterViewPadding == viewPadding &&
        _rasterTextScaler == textScaler) {
      return;
    }
    final first = _rasterSize == null;
    _rasterSize = size;
    _rasterPadding = padding;
    _rasterViewPadding = viewPadding;
    _rasterTextScaler = textScaler;
    // 首次登记不算“变化”；之后任何窗口几何变化都让旧光栅失效。
    // 驻留期首页不可见、不会被绘制，所以这里清理是零成本的：真正重新抓光栅
    // 发生在返回首帧（此时页面还是整屏，看不出来）。
    if (!first && _snapshotOn) _controller.clear();
  }

  @override
  void didUpdateWidget(covariant _BelowPageSink oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_onAnimationStatus);
      widget.animation.addStatusListener(_onAnimationStatus);
    }
    _syncSnapshotting();
  }

  void _onAnimationStatus(AnimationStatus status) => _syncSnapshotting();

  /// 依据当前策略决定是否持有快照名额；名额不足时退化为实时绘制。
  void _syncSnapshotting() {
    final want =
        widget.allowSnapshotting &&
        (!_snapshotOnlyWhileAnimating || widget.animation.isAnimating);
    if (want == _snapshotOn) {
      _controller.allowSnapshotting = _slotHeld && want;
      return;
    }
    if (want) {
      if (!_slotHeld) {
        _slotHeld = _acquireSnapshotSlot();
        if (!_slotHeld) return; // 名额用完：保持实时绘制，本次放弃
      }
    } else if (_slotHeld) {
      _releaseSnapshotSlot();
      _slotHeld = false;
    }
    _snapshotOn = want;
    _controller.allowSnapshotting = want;
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onAnimationStatus);
    if (_slotHeld) _releaseSnapshotSlot();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.animation,
      // child 实例跨帧不变，且下面返回的包装结构恒定：
      // 结构一变（哪怕只是多套一层），下层页面的整棵 Element 会被重建
      child: widget.child,
      builder: (context, child) {
        final value = widget.animation.value;
        final t = value <= 0.001
            ? 0.0
            : (widget.animation.status == AnimationStatus.reverse
                  ? Curves.easeInCubic.transform(value)
                  : Curves.easeOutCubic.transform(value));
        return Transform.scale(
          scale: widget.route.heroDisabled ? 1 : 1 - _belowPageSinkScale * t,
          child: _cappedSnapshot(context, _controller, child!),
        );
      },
    );
  }
}

class VideoCardHero extends StatefulWidget {
  const VideoCardHero({
    super.key,
    required this.tag,
    required this.surfaceColor,
    required this.child,
    this.cornerRadius = _cardRadius,
  });

  final Object tag;

  final Color surfaceColor;
  final Widget child;

  final double cornerRadius;

  @override
  State<VideoCardHero> createState() => _VideoCardHeroState();
}

class _VideoCardHeroState extends State<VideoCardHero> {
  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: widget.tag,
      curve: Curves.linear,
      reverseCurve: Curves.linear,
      transitionOnUserGestures: true,
      flightShuttleBuilder: _buildFlightShuttle,
      // 飞行期间原位显示卡片副本：进入时淡出、返回时淡入
      child: _CardSurface(
        radius: widget.cornerRadius,
        cardColor: widget.surfaceColor,
        child: widget.child,
      ),
    );
  }

  @override
  void dispose() {
    clearPendingVideoCardTransition(widget.tag);
    super.dispose();
  }
}

class VideoPageHeroTarget extends StatefulWidget {
  const VideoPageHeroTarget({
    super.key,
    required this.tag,
    required this.child,
  });

  final Object tag;
  final Widget child;

  @override
  State<VideoPageHeroTarget> createState() => _VideoPageHeroTargetState();
}

class _VideoPageHeroTargetState extends State<VideoPageHeroTarget> {
  ModalRoute<dynamic>? _route;
  Animation<double>? _routeAnimation;

  /// [fix] 弱引用持有来源卡片：原实现直接持有 RenderBox，若播放页长期驻留，
  /// 会一直拖住首页那张卡片（可能早已滚出/重建）的 RenderBox，阻止其回收。
  WeakReference<RenderBox>? _sourceBox;

  /// 来源卡片在屏幕上的矩形。
  Rect? _sourceRect;

  bool _entryCompleted = false;

  /// 进入时的视口尺寸：返回时若窗口尺寸变了（旋转/折叠/分屏/小窗），放弃动画
  Size? _sourceViewport;

  /// 飞行期间把整页内容栅格化成一张图，只缩放这张图
  final SnapshotController _snapshotController = SnapshotController();
  bool _snapshotOn = false;
  bool _snapshotSlotHeld = false;

  @override
  void initState() {
    super.initState();
    if (hasPendingVideoCardTransition(widget.tag)) {
      final box = _pendingVideoTransition!.box.target;
      // 取 cid 等异步流程期间卡片可能已被移出树，此时退化为普通进入
      if (box != null && box.attached && box.hasSize) {
        _sourceBox = WeakReference(box);
        _sourceRect = box.localToGlobal(Offset.zero) & box.size;
      }
      _pendingVideoTransition = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sourceRect == null) return;
    _route = ModalRoute.of(context);
    final animation = _route?.animation;
    if (identical(animation, _routeAnimation)) return;
    _routeAnimation?.removeStatusListener(_handleAnimationStatus);
    _routeAnimation = animation;
    animation?.addStatusListener(_handleAnimationStatus);
    if (animation != null) _handleAnimationStatus(animation.status);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    // 只在飞行期间开快照；落地后恢复实时绘制（这时页面才需要被重绘）
    _setSnapshotting(_snapshotVideoPage && status.isAnimating);
    if (status == AnimationStatus.completed && _route?.offstage == false) {
      _entryCompleted = true;
    }
    // 返回飞行会把卡片封面整棵子树摘掉、落地那帧才重建，而 ImageCache 已被
    // RouteCoverGate 清空：这里提前解回缩略图，重建后同步命中、不闪占位图。
    if (_entryCompleted && status == AnimationStatus.reverse && mounted) {
      if (_cardCoverHandoffs[widget.tag] case final cover?) {
        precacheImage(cover, context, onError: (_, _) {});
      }
    }
  }

  /// 是否正在把播放页收回卡片（含手势拖拽返回）
  bool get _returning =>
      _entryCompleted &&
      (_routeAnimation?.status == AnimationStatus.reverse ||
          (_route?.popGestureInProgress ?? false));

  /// 返回方向的飞行终点
  Rect get _liveSourceRect {
    final box = _sourceBox?.target;
    if (box == null || !box.attached || !box.hasSize) return _sourceRect!;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// 开/关整页快照；名额用完时退化为实时绘制（本次调用直接放弃）
  void _setSnapshotting(bool on) {
    if (on == _snapshotOn) return;
    if (on) {
      if (!_snapshotSlotHeld) {
        _snapshotSlotHeld = _acquireSnapshotSlot();
        if (!_snapshotSlotHeld) return;
      }
    } else if (_snapshotSlotHeld) {
      _releaseSnapshotSlot();
      _snapshotSlotHeld = false;
    }
    _snapshotOn = on;
    _snapshotController.allowSnapshotting = on;
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_handleAnimationStatus);
    if (_snapshotSlotHeld) _releaseSnapshotSlot();
    _snapshotController.dispose();
    _sourceBox = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = _routeAnimation;
    if (_sourceRect == null || animation == null) return widget.child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // 退化情况：视口为 0 时缩放比会变成 NaN
        if (size.isEmpty) return widget.child;
        final viewport = Offset.zero & size;
        // 每帧都要用到的原点在布局期算一次即可（本帧内不会变）
        final box = context.findRenderObject();
        final origin = box is RenderBox && box.hasSize
            ? box.localToGlobal(Offset.zero)
            : Offset.zero;
        final pageContent = SizedBox.fromSize(
          size: size,
          child: RepaintBoundary(child: widget.child),
        );
        // 进入时的视口尺寸：返回时用它判断窗口是否变过
        final sourceViewport = _sourceViewport ??= size;
        return AnimatedBuilder(
          animation: animation,
          child: pageContent,
          builder: (context, child) {
            final returning = _returning;
            // 终点每帧现量：返回时下层首页正在浮起，卡片每秒都在换位置，
            // 只有现量才能让落点等于动画结束那一刻露出来的真卡片
            final target = returning ? _liveSourceRect : _sourceRect!;
            final source = target.shift(-origin);
            final horizontal = _isHorizontalFlight(target.size, size);
            final openCurve = _openCurveFor(horizontal);
            final expansion = openCurve.transform(animation.value);
            final contraction = _closeCurve.transform(1 - animation.value);
            // 页面矩形即唯一的转场载体：进入时从卡片展开，返回时收回卡片
            final pageRect = returning
                ? Rect.lerp(viewport, source, contraction)!
                : Rect.lerp(source, viewport, expansion)!;
            final route = _route;
            final heroDisabled =
                route is VideoPageTransitionRoute && route.heroDisabled;
            // 返回期间窗口尺寸变了（旋转/折叠/分屏/小窗）：放弃一镜到底
            final windowChanged = returning && sourceViewport != size;
            if (!heroDisabled && windowChanged) {
              // [fix] 仅在需要时改写，避免 build 期间每帧重复赋值
              if (route is VideoPageTransitionRoute) route.heroDisabled = true;
            }
            // 路由侧已放弃一镜到底（批量退出在 didPop 前置位、或窗口尺寸变化）
            // 时页面自己也要退化成整页，否则默认转场会叠加在本页每帧算的矩阵上
            final fallback = heroDisabled || windowChanged;
            final visualRect = fallback ? viewport : pageRect;
            // 飞行卡片圆角：贴近卡片时取卡片圆角，展开到全屏时收敛到 0
            final cardRadius = fallback
                ? 0.0
                : _cardRadius * (returning ? contraction : 1 - expansion);
            final scrimAlpha = _scrimOpacity * expansion;
            final scrimVisible =
                !fallback &&
                animation.status != AnimationStatus.completed &&
                scrimAlpha > _paintEpsilon;
            // 退化（批量退出 / 窗口变化）时页面是整页实时内容，不该再冻结
            final ticking =
                fallback ||
                !_freezePageWhileFlying ||
                animation.status == AnimationStatus.completed;
            final pageContentChild = TickerMode(
              enabled: ticking,
              child: child!,
            );
            // 页面内容按视口尺寸静态布局，每帧只更新变换与裁剪；
            // 缩放比等价于 FittedBox(BoxFit.cover, topCenter)
            final scaleX = visualRect.width / size.width;
            final scaleY = visualRect.height / size.height;
            final pageScale = scaleX > scaleY ? scaleX : scaleY;
            // 平移 + 缩放合成一个矩阵，省掉一层 Transform
            final pageTransform = Matrix4.diagonal3Values(pageScale, pageScale, 1)
              ..setTranslationRaw(
                visualRect.left +
                    (visualRect.width - size.width * pageScale) / 2,
                visualRect.top,
                0,
              );
            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  key: const ValueKey('video-transition-scrim'),
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(
                        alpha: scrimVisible ? scrimAlpha : 0,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  key: const ValueKey('video-transition-page-position'),
                  child: ClipPath(
                    key: const ValueKey('video-transition-page-container'),
                    clipBehavior: Clip.antiAlias,
                    clipper: _PageRectClipper(visualRect, cardRadius),
                    // 快照按 1:1 栅格化，缩放只作用于纹理
                    child: Transform(
                      transform: pageTransform,
                      child: _cappedSnapshot(
                        context,
                        _snapshotController,
                        pageContentChild,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  key: const ValueKey('video-transition-hero-position'),
                  child: IgnorePointer(
                    child: Hero(
                      tag: widget.tag,
                      curve: Curves.linear,
                      reverseCurve: Curves.linear,
                      transitionOnUserGestures: true,
                      flightShuttleBuilder: _buildFlightShuttle,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// 把整页内容裁到当前页面矩形；圆角随展开进度由卡片圆角收敛到 0，
/// 使飞行中的“卡片”与卡片本体圆角一致，落到全屏时不残留圆角。
class _PageRectClipper extends CustomClipper<Path> {
  const _PageRectClipper(this.rect, this.radius);

  final Rect rect;

  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));

  @override
  bool shouldReclip(_PageRectClipper oldClipper) =>
      oldClipper.rect != rect || oldClipper.radius != radius;
}

/// 卡片侧 Hero 的类型标记（[_buildFlightShuttle] 靠它识别），并携带飞行层的底色与圆角。
/// 不自己裁剪：卡片本体的 `Card(clipBehavior: Clip.hardEdge)` 已经裁过圆角。
class _CardSurface extends StatelessWidget {
  const _CardSurface({
    required this.child,
    required this.cardColor,
    this.radius = _cardRadius,
  });

  final Widget child;
  final double radius;

  final Color cardColor;

  @override
  Widget build(BuildContext context) => child;
}

Offset _flightBoxOrigin(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero)
      : Offset.zero;
}

Widget _buildFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final returning = direction == HeroFlightDirection.pop;
  final cardContext = returning ? toHeroContext : fromHeroContext;
  final pageContext = returning ? fromHeroContext : toHeroContext;
  final cardHero = cardContext.widget;
  if (cardHero is! Hero || cardHero.child is! _CardSurface) {
    return const SizedBox.shrink();
  }
  final cardSurface = cardHero.child as _CardSurface;
  final cardBox = cardContext.findRenderObject();
  final pageBox = pageContext.findRenderObject();
  if (cardBox is! RenderBox || !cardBox.hasSize || cardBox.size.isEmpty) {
    return const SizedBox.shrink();
  }
  if (pageBox is! RenderBox || !pageBox.hasSize || pageBox.size.isEmpty) {
    return const SizedBox.shrink();
  }
  return _FlightCardLayer(
    animation: ModalRoute.of(pageContext)?.animation ?? animation,
    flightContext: flightContext,
    returning: returning,
    cardRect: cardBox.localToGlobal(Offset.zero) & cardBox.size,
    viewportRect: pageBox.localToGlobal(Offset.zero) & pageBox.size,
    cardColor: cardSurface.cardColor,
    radius: cardSurface.radius,
  );
}

class _FlightCardLayer extends StatefulWidget {
  const _FlightCardLayer({
    required this.animation,
    required this.flightContext,
    required this.returning,
    required this.cardRect,
    required this.viewportRect,
    required this.cardColor,
    required this.radius,
  });

  final Animation<double> animation;
  final BuildContext flightContext;

  final bool returning;

  final Rect cardRect;

  final Rect viewportRect;

  final Color cardColor;

  final double radius;

  @override
  State<_FlightCardLayer> createState() => _FlightCardLayerState();
}

class _FlightCardLayerState extends State<_FlightCardLayer> {
  late final BorderRadius _radius = BorderRadius.all(
    Radius.circular(widget.radius),
  );

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.animation,
      builder: (context, _) {
        final progress = widget.animation.value;
        final horizontal = _isHorizontalFlight(
          widget.cardRect.size,
          widget.viewportRect.size,
        );
        // 只保留一层纯色面：进入时盖住卡片位置，避免页面被压缩进小矩形时穿帮
        final veilAlpha = widget.returning
            ? 0.0
            : 1 - _veilFadeCurve.transform(progress);
        if (veilAlpha <= _paintEpsilon) {
          return const SizedBox.shrink();
        }
        final openProgress = _openCurveFor(horizontal).transform(progress);
        final rect = Rect.lerp(
          widget.cardRect,
          widget.viewportRect,
          openProgress,
        )!;
        final flightOrigin = horizontal
            ? rect.topLeft
            : _flightBoxOrigin(widget.flightContext);
        final localRect = rect.shift(-flightOrigin);
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            Positioned.fromRect(
              key: const ValueKey('video-transition-card-layer'),
              rect: localRect,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.cardColor.withValues(alpha: veilAlpha),
                  borderRadius: _radius,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
