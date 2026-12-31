import 'dart:async' show StreamSubscription, Timer, TimeoutException, unawaited;
import 'dart:convert' show ascii;
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_transition.dart';
import 'package:PiliPlus/harmony_adapt/harmony_channel.dart';
import 'package:PiliPlus/harmony_adapt/orientation/orientation_policy.dart';
import 'package:PiliPlus/harmony_adapt/window/window_facts.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart'
    show kMaxVolume;
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/services/media_kit_state.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/ohos_hdr_output.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/plugin/pl_player/utils/ohos_pip_texture.dart';
import 'package:PiliPlus/plugin/pl_player/utils/output_playback_intent.dart';
import 'package:PiliPlus/plugin/pl_player/utils/player_rebuild_queue.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/screenshot_layout.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/asset_utils.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/native_geometry_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:floating/floating.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart'
    show DeviceOrientation, HapticFeedback, KeyDownEvent;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:os_type/os_type.dart';
import 'package:path/path.dart' as path;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, Rectangle;
import 'package:window_manager/window_manager.dart';

typedef PlayCallback = Future<void>? Function();
typedef PlayOwner = ({String tag, Type? type});

class PlPlayerController with BlockConfigMixin, AudioNormalizationMixin {
  Player? _videoPlayerController;

  /// 播放器控制器。用 Rx 承载而不是普通字段：它的创建/释放都发生在异步链路
  /// 里（换源、初始化失败、退后台清内存），与页面「可以开始播放」的时机并不同
  /// 步。页面侧靠 `videoController == null` 决定是否挂载 PLVideoPlayer，普通字
  /// 段的变化读不到，守卫就会在控制器为空时把播放器视图挂上去，命中
  /// `_PLVideoPlayerState.initState` 里的空断言而整页报错。
  final Rxn<VideoController> _videoControllerNotifier = Rxn<VideoController>();

  /// setDataSource 与渲染路径重建共用的串行队列，见 [PlayerRebuildQueue]。
  late final PlayerRebuildQueue _playerQueue = PlayerRebuildQueue(
    hasPlayer: () => _videoPlayerController != null,
    isStale: () => switch (_pipTexture.value) {
      final texture? => !isPipMode || texture.failed,
      null => _appliedOutput != _ohosOutput,
    },
    rebuild: _rebuildForRenderPath,
    onError: _onRenderPathRebuildFailed,
  );

  /// 渲染路径重建**完成**后自增（新播放器已经 open 好）。
  ///
  /// 与 [videoController] 的变化不同：后者在 VideoController 刚被替换时就变了，
  /// 供 UI 尽快改挂新 controller，那时 `player.open()` 还没调用；这时候去设字幕
  /// 轨之类的东西会被随后的 loadfile 丢掉。页面级、需要播放器真正就绪的重挂
  /// 逻辑要订阅这一个。
  ///
  /// 只在 [_rebuildForRenderPath] 里自增——正常的 setDataSource 流程有 onInit 收口，
  /// 不需要也不应该重复触发。
  final RxInt playerRebuilt = 0.obs;

  static PlPlayerController? _instance;

  PlayerStatus playerStatus = .paused;

  final Rx<DataStatus> dataStatus = Rx(.none);

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final RxInt seekPosition = RxInt(0);
  int get progress =>
      isSeeking.value && hoverDx == null ? seekPosition.value : position.value;

  int get positionInMilliseconds =>
      videoPlayerController?.state.position.inMilliseconds ?? 0;

  final RxInt buffered = RxInt(0);

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    duration.value = value.inSeconds;
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? Pref.desktopVolume : 1.0,
  );

  /// 实际音量
  final actualVolume = 0.0.obs;
  final setSystemBrightness = Pref.setSystemBrightness;

  final RxDouble brightness = (-1.0).obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  bool isLive = false;

  bool _isVertical = false;

  final Rx<VideoFitType> videoFit = Rx(.contain);

  late final RxBool continuePlayInBackground =
      Pref.continuePlayInBackground.obs;

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  String? _bvid;
  int? cid;

  /// 当前数据源由哪个页面控制器建立。播放器是单例，而视频页 / 直播页可以叠加
  /// （从视频页再点开一个视频），链路变化这类被动事件必须据此判断自己是否仍是
  /// 播放器的持有者，否则后台的页面会把播放器抢回自己的源。
  Object? sourceOwner;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  int? width;
  int? height;

  late final tryLook = !Accounts.get(AccountType.video).isLogin && Pref.p1080;

  late DataSource dataSource;
  Volume? _volume;
  Duration? _lastValidPosition;
  bool _isRefreshingPlayer = false;
  int _dataSourceLoadSeq = 0;
  int _playbackRevision = 0;

  Timer? _timer;

  // 鸿蒙：mpv 的 ohaudio 音频输出感知不到系统音频打断（如其他 app 抢占焦点），
  // 被打断后 mpv 仍自认为在播放，进度停滞、UI 按钮状态错误且无法点击恢复。
  // 用位置停滞检测兜底：播放中且非缓冲时位置连续数秒不前进，视为被系统打断。
  Timer? _stallWatchdog;
  int? _stallLastPosition;
  int _stallTicks = 0;
  bool _audioInterrupted = false;

  // 鸿蒙弱网下外挂音轨（audio-files）会因连接失败被 mpv 从 track-list 彻底移除，
  // 只剩 auto/no 两个伪项：画面继续正常播放，却永久无声。这种丢失不能靠
  // media_kit 的 playback guard 救——guard 只在 hasAudio 为真时补救，而音轨被
  // 移除后 hasAudio 已是 false，它判定"这个片源本来就没有音频"直接跳过。
  //
  // 恢复只能由打开失败事件驱动（不轮询）：mpv 报 "Can not open external file"
  // 时重新挂载一次外挂音轨。用缓存 URL 先试，失败按退避重试，并限制次数。
  int _audioReviveAttempts = 0;
  Timer? _audioReviveTimer;
  DateTime? _audioReviveNextAt;

  /// 同一片源最多重新挂载几次外挂音轨，超过即放弃（避免对确实拿不到的流死循环）
  static const int _maxAudioReviveAttempts = 6;

  // 视频流（主文件）打开失败的重新拉取。
  //
  // 视频与音轨的关键差异：音轨重挂用的是同一条已缓存 URL（失败可以退让），而
  // 视频重开换的是整条播放源。B 站 CDN 链接带 deadline/upsig 签名，切网后旧
  // 签名可能已失效，重放旧 URL 注定失败。所以这里的策略分两段：
  //   1. 快速段：重开缓存 URL（多数瞬时抖动在这一步就好了）
  //   2. 慢速段：改由页面重新请求 playurl 换新签名，并以长间隔持续重试
  //
  // 计数语义是"连续失败次数"，播放真正恢复即清零——绝不能让它变成一次性的
  // 累计预算，否则同一播放器生命周期内累计若干次错误后就永久放弃。
  int _streamRetryAttempts = 0;
  Timer? _streamRetryTimer;
  DateTime? _streamRetryNextAt;
  int? _streamRetryStallPositionMs;
  int? _recoveryBaselinePosMs;

  /// 首次收到流错误后的自愈观察期：给 mpv `stream-lavf-o: reconnect=1` 与已有缓冲区留出恢复窗口
  static const Duration _streamRetryInitialDelay = Duration(seconds: 3);

  /// 快速段（重开缓存 URL）的尝试次数上限，超过后转入慢速段
  static const int _streamRetryFastAttempts = 3;

  /// 快速段的退避基数：2.5s、5s、10s…
  static const Duration _streamRetryFastBase = Duration(milliseconds: 2500);

  /// 慢速段的固定间隔：换签名有网络开销，不宜过密
  static const Duration _streamRetrySlowInterval = Duration(seconds: 30);

  /// 重试后需连续非缓冲推进满该时长，才认定播放真正恢复并清零连续失败计数
  static const int _recoveryConfirmAdvanceMs = 500;

  Box setting = GStorage.setting;

  // final Durations durations;

  String get bvid => _bvid!;

  /// 当前播放视频的标识、进度与播放状态快照，用于鸿蒙跨设备接续；
  /// 直播（由 LiveRoomController 提供快照）或无视频时为 null
  Map<String, dynamic>? get playSnapshot {
    if (isLive || _bvid == null || cid == null) {
      return null;
    }
    return {
      'type': 'video',
      'aid': _aid,
      'bvid': _bvid,
      'cid': cid,
      'epid': _epid,
      'seasonId': _seasonId,
      'pgcType': _pgcType,
      'videoType': _videoType.name,
      'progress': positionInMilliseconds,
      'playing': playerStatus.isPlaying,
      'onlyPlayAudio': onlyPlayAudio.value,
    };
  }

  /// 视频播放速度
  double get playbackSpeed => _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  Player? get videoPlayerController => _videoPlayerController;

  /// 底层 Player 是否已不可用。
  ///
  /// media_kit 的 NativePlayer 一旦 dispose，任何 API（play/pause/seek/
  /// setSubtitleTrack…）都会抛 `[Player] has been disposed`。页面退出、
  /// 换源期间异步链路仍可能继续跑，调用前先用它兜底。
  bool get playerDisposed {
    final platform = _videoPlayerController?.platform;
    return platform == null || (platform is NativePlayer && platform.disposed);
  }

  /// [videoController] instance of Player
  VideoController? get videoController => _videoControllerNotifier.value;

  bool isMuted = false;

  /// 听视频
  late final RxBool onlyPlayAudio = false.obs;

  /// 镜像
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
    // 竖屏视频（含竖屏直播流）：同步给方向策略，在手机竖屏播放形态设备的
    // 播放页整页锁竖向（非全屏与全屏一致），避免转动设备时窗口先转再被拉回。
    if (OS.isHarmony) OrientationPolicy.setVideoVertical(value);
  }

  /// 弹幕开关
  late final RxBool enableShowDanmaku = Pref.enableShowDanmaku.obs;
  late final RxBool enableShowLiveDanmaku = Pref.enableShowLiveDanmaku.obs;
  RxBool get enableShowDanmakuAdaptive =>
      isLive ? enableShowLiveDanmaku : enableShowDanmaku;

  late final bool autoPiP = Pref.autoPiP;
  bool get isPipMode =>
      ((Platform.isAndroid || OS.isHarmony) && Floating().isPipMode) ||
      (PlatformUtils.isDesktop && isDesktopPip);

  /// [isPipMode] 的响应式镜像（仅鸿蒙由 onPipModeChanged 驱动）。页面布局
  /// 依赖 isPipMode 时应同时监听它触发重建，否则 PiP 结束时若无视口变化
  /// 页面会滞留在画中画布局。
  final RxBool pipModeRx = false.obs;
  late bool isDesktopPip = false;
  late nativeapi.Rectangle _lastWindowBounds;
  static nativeapi.Rectangle? _lastPipBounds;

  nativeapi.Rectangle _adjustPipBounds(
    nativeapi.Rectangle lastRect,
    nativeapi.Size size,
    double aspectRatio,
  ) {
    final lastSize = lastRect.size;
    final lastOrientation = lastSize.orientation;
    final orientation = size.orientation;

    if (lastOrientation != orientation) {
      final double width, height;
      switch (orientation) {
        case .portrait:
          if (lastSize.width > size.height) {
            height = min(lastSize.width, _lastWindowBounds.size.height);
            width = height * aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
        case .landscape:
          if (lastSize.height > size.width) {
            width = lastSize.height;
            height = width / aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
      }

      return _lastPipBounds = nativeapi.Rectangle(
        x: lastRect.x,
        y: lastRect.y,
        width: width,
        height: height,
      );
    }
    return _lastPipBounds = nativeapi.Rectangle(
      x: lastRect.x,
      y: lastRect.y,
      width: lastSize.width,
      height: lastSize.width / aspectRatio,
    );
  }

  bool updatePipBounds(Window window) {
    if (isDesktopPip) {
      _lastPipBounds = window.bounds;
      return true;
    }
    return false;
  }

  late final showWindowTitleBar = Pref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;
  void setAlwaysOnTop(bool value, {Window? window}) {
    window ??= WindowController.instance.window;
    if (window == null) return;

    isAlwaysOnTop.value = value;
    window.isAlwaysOnTop = value;
  }

  void exitDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    isDesktopPip = false;
    isFullScreen.value = false;
    if (showWindowTitleBar) window.titleBarStyle = .normal;
    window
      ..minimumSize = DeviceUtils.desktopMinSize
      ..bounds = _lastWindowBounds
      ..aspectRatio = 0;
    setAlwaysOnTop(false, window: window);
  }

  void enterDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    if (isFullScreen.value) return;

    isDesktopPip = true;
    isFullScreen.value = true;

    _lastWindowBounds = window.bounds;

    if (showWindowTitleBar) window.titleBarStyle = .hidden;

    const shortSide = 280.0;
    const minShortSide = 160.0;
    final nativeapi.Size size;
    final nativeapi.Size minimumSize;
    final state = videoPlayerController!.state;
    int width = state.width ?? this.width ?? 16;
    int height = state.height ?? this.height ?? 9;
    if (width == 0) width = this.width ?? 16;
    if (height == 0) height = this.height ?? 9;
    final aspectRatio = width / height;
    if (height > width) {
      size = nativeapi.Size(width: shortSide, height: shortSide / aspectRatio);
      minimumSize = nativeapi.Size(
        width: minShortSide,
        height: minShortSide / aspectRatio,
      );
    } else {
      size = nativeapi.Size(width: shortSide * aspectRatio, height: shortSide);
      minimumSize = nativeapi.Size(
        width: minShortSide * aspectRatio,
        height: minShortSide,
      );
    }

    window.minimumSize = minimumSize;
    setAlwaysOnTop(true, window: window);
    if (_lastPipBounds != null) {
      window.bounds = _adjustPipBounds(_lastPipBounds!, size, aspectRatio);
    } else {
      window.contentSize = size;
    }
    window.aspectRatio = aspectRatio;
  }

  void toggleDesktopPip() {
    if (isDesktopPip) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  late bool _isAutoEnterPip = false;
  bool get isAutoEnterPip => _isAutoEnterPip;

  static bool get _isCurrVideoPage {
    final routing = Get.routing;
    if (routing.route is! GetPageRoute) {
      return false;
    }
    return _isVideoPage(routing.current);
  }

  static bool _isVideoPage(String routeName) {
    return routeName == '/videoV' || routeName == '/liveRoom';
  }

  Future<PiPStatus> enterPip({bool isAuto = false}) {
    // 鸿蒙「横屏小窗」（系统小窗内切全屏，见 WindowFacts.isMiniWindowLandscape）
    // 下手动进画中画只有黑屏：此时 floating 插件走 freeform 分支，先
    // moveAbilityToBackground 再 startPiP，PiP 窗口的内容节点（customUIController，
    // 由应用侧 ArkUI 承载）在应用已退到后台之后才创建——实测日志里主窗口
    // visibility 1→0 比 "PiP XComponent loaded" 还早，且首帧尺寸也是错的
    // （808x454vp，135ms 后才纠正为 413x232vp）。
    // 小窗内不切全屏时同样走 freeform 分支但画面正常，故拦截条件取横屏小窗而非小窗。
    // 这里直接拒绝，由调用方提示"当前处于系统小窗，无法进入画中画"。
    // 退后台自动进入（isAuto，走系统 auto-start，次序正常）不受影响。
    if (!isAuto && OS.isHarmony && WindowFacts.isMiniWindowLandscape) {
      return Future.value(PiPStatus.unavailable);
    }
    if (videoPlayerController != null) {
      final state = videoPlayerController!.state;
      if (Platform.isIOS) {
        if (videoController?.id.value case final textureId?) {
          IOSPipHelper.enter(
            textureId,
            width: state.width == 0 ? width : state.width,
            height: state.height == 0 ? height : state.height,
            autoEnter: isAuto,
            state: _iosPipState(state),
          );
          return Future.value(PiPStatus.enabled);
        }
        return Future.value(PiPStatus.unavailable);
      }
      return PageUtils.enterPip(
        isAuto: isAuto,
        width: state.width == 0 ? width : state.width,
        height: state.height == 0 ? height : state.height,
      );
    }
    return Future.value(PiPStatus.unavailable);
  }

  void _disableAutoEnterPip() {
    if (_isAutoEnterPip) {
      if (OS.isHarmony) {
        Floating().setAutoPip(false);
      } else if (Platform.isIOS) {
        IOSPipHelper.disableAutoEnter();
      } else {
        Utils.channel.invokeMethod('setPipAutoEnterEnabled', {
          'autoEnable': false,
        });
      }
    }
  }

  Map<String, Object> _iosPipState(PlayerState state, [Duration? position]) {
    return {
      'isPlaying': playerStatus.isPlaying,
      'isBuffering': isBuffering.value,
      'isLive': isLive,
      'position': (position ?? state.position).inMilliseconds,
      'duration': durationInMilliseconds,
      'speed': state.rate,
    };
  }

  void _updateIOSPip([Duration? position]) {
    if (Platform.isIOS && IOSPipHelper.needsUpdate) {
      if (_videoPlayerController case final player?) {
        IOSPipHelper.update(_iosPipState(player.state, position));
      }
    }
  }

  // 弹幕相关配置
  late final enableTapDm = PlatformUtils.isMobile && Pref.enableTapDm;
  late final enableTwoFingerDoubleTapDm =
      PlatformUtils.isMobile && Pref.enableTwoFingerDoubleTapDm;
  late RuleFilter filters = Pref.danmakuFilterRule;
  // 关联弹幕控制器
  DanmakuController<DanmakuExtra>? danmakuController;
  bool showDanmaku = true;
  Set<int> dmState = <int>{};
  late final mergeDanmaku = Pref.mergeDanmaku;
  late final String midHash = getCrc32(
    ascii.encode(Accounts.main.mid.toString()),
    0,
  ).toRadixString(16);
  late final RxDouble danmakuOpacity = Pref.danmakuOpacity.obs;

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late double longPressSpeedFactor = Pref.longPressSpeedFactor;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  int? tmpSubtitlePaddingB;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  final bool showVipDanmaku = Pref.showVipDanmaku; // loop unswitching
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableScrollVolume = Pref.enableScrollVolume;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final fastForBackwardInSeconds = Pref.fastForBackwardDuration;
  late final fastForBackwardDuration = Duration(
    seconds: fastForBackwardInSeconds,
  );

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  late final showDmChart = Pref.showDmChart;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;
  late final bool pipNoDanmaku = Pref.pipNoDanmaku;

  late final bool tempPlayerConf = Pref.tempPlayerConf;

  late int? cacheVideoQa = PlatformUtils.isMobile || Platform.isLinux
      ? null
      : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  bool enableHeart = true;
  late final String? hwdec = Pref.enableHA ? Pref.hardwareDecoding : null;

  late final bool enableHDR = Pref.enableHDR;

  /// 当前播放源的画质，用于判断是否为 HDR 片源。由 [setDataSource] 传入。
  VideoQuality? _hdrQuality;

  /// 鸿蒙上现在需要的视频输出，规则见 [OhosHdrOutput.output]；其他平台为 null。
  ///
  /// 平台视图没有单独的开关：关掉它等于关掉 HDR（元数据会在 Flutter 纹理那一步
  /// 丢光），所以它不是一个用户能做的取舍，跟随「启用 HDR 视频」即可。
  OhosOutput? get _ohosOutput => OS.isHarmony
      ? OhosHdrOutput.output(
          hdrEnabled: enableHDR,
          quality: _hdrQuality,
          displayHasNoHdr: HarmonyChannel.displayHasNoHdr,
          displayMaySupportVivid: HarmonyChannel.displayMaySupportHdrVivid,
          pipMode: isPipMode,
          peakNits: Pref.hdrPeakNits,
          matchVideo: Pref.hdrMatchVideoPeak,
        )
      : null;

  /// 当前播放器创建时用的输出。
  ///
  /// 画中画期间保留原配置，返回时确认面板能力、峰值等仍然匹配才可复用。
  OhosOutput? _appliedOutput;
  final _pipTexture = Rxn<OhosPipTexture>();
  final _hdrViewGeneration = 0.obs;
  int get hdrViewGeneration => _hdrViewGeneration.value;
  bool get usesHdrView => _appliedOutput?.platformView == true;
  int? get pipTextureId => _pipTexture.value?.textureId;
  final _playbackIntent = OutputPlaybackIntent();

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle get subTitleStyle => TextStyle(
    height: 1.5,
    fontSize:
        16 * (isFullScreen.value ? subtitleFontScaleFS : subtitleFontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[subtitleFontWeight],
    backgroundColor: subtitleBgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: subtitleBgOpacity),
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: subtitleBgOpacity == 0
          ? subTitleStyle.copyWith(
              color: null,
              background: null,
              backgroundColor: null,
              foreground: Paint()
                ..color = Colors.black
                ..style = PaintingStyle.stroke
                ..strokeWidth = subtitleStrokeWidth,
            )
          : null,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaler: TextScaler.noScaling,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    tmpSubtitlePaddingB = null;
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    updateSubtitleStyle();
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(
    PlayCallback? playCallBack, {
    PlayOwner? playOwner,
  }) {
    _playCallBack = playCallBack;
    _playOwner = playOwner;
  }

  static PlayOwner? _playOwner;
  static PlayOwner? get playOwner => _playOwner;
  static PlayCallback? _playCallBack;

  // 返回动画结束才 dispose，此时下层页面可能已经重新注册了系统播控。
  static void clearPlayCallBack(String tag) {
    if (_playOwner?.tag == tag) setPlayCallBack(null);
  }

  static Future<void>? playIfExists() {
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    if (_instance?._intendsToPlay ?? false) {
      return _instance?.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(Duration position) {
    return _instance?.seekTo(position);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  StreamSubscription<OrientationParams>? _orientationListener;
  // 对齐上游 ：监听旋转状态，Android/鸿蒙由checkIsAutoRotate原生读取系统旋转设置
  bool get checkIsAutoRotate =>
      (Platform.isAndroid || OS.isHarmony) && mode != .gravity;

  /// 传感器报竖屏后，延迟确认再自动退出全屏的定时器。
  ///
  /// 鸿蒙侧的方向分类按 pitch/roll 判定（native_device_orientation fork 的
  /// SensorOrientationListener），在侧躺、斜举、接近平放这些边界姿态下会偶发
  /// 单帧误报竖屏。收到即退出全屏的话，紧接着下一帧回到横屏又会被 landscape
  /// 分支自动拉回全屏，表现为「全屏自己退出又进入」。这里等设备确实稳定在
  /// 竖屏之后再退，单帧误报会被后续的横屏事件取消掉。
  Timer? _autoExitFsTimer;

  /// 自动退出全屏前的确认时长。取值需大于误报的持续时间（几十~几百毫秒），
  /// 同时又不至于让「真的转回竖屏」的退出手感明显变迟钝。
  static const _autoExitFsDelay = Duration(milliseconds: 500);

  void _cancelAutoExitFs() {
    _autoExitFsTimer?.cancel();
    _autoExitFsTimer = null;
  }

  /// 延迟确认后自动退出全屏。确认时重新校验全部前置条件，期间发生的任何变化
  /// （转回横屏、手动进/退全屏、锁定控件、换成竖屏视频）都会让本次退出作废。
  void _scheduleAutoExitFullScreen(DeviceOrientation orientation) {
    _cancelAutoExitFs();
    _autoExitFsTimer = Timer(_autoExitFsDelay, () {
      _autoExitFsTimer = null;
      if ((OS.isHarmony && WindowFacts.isWindowMode) ||
          _orientation != orientation ||
          !isFullScreen.value ||
          isManualFS ||
          horizontalScreen ||
          _isVertical ||
          controlsLock.value) {
        return;
      }
      // 自动退出必须显式传 isManualFS: false，否则会按默认值记成手动退出：
      // 既翻错 isManualFS 的语义，也会白白开启 600ms 的自动进全屏抑制窗。
      triggerFullScreen(
        status: false,
        orientation: orientation,
        isManualFS: false,
      );
    });
  }

  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
    _cancelAutoExitFs();
  }

  void _onOrientationChanged(OrientationParams param) {
    final deviceOrientation = param.orientation;
    if (deviceOrientation == null) return;
    _orientation = deviceOrientation;
    if (OS.isHarmony && WindowFacts.isWindowMode) {
      _cancelAutoExitFs();
      return;
    }
    if (Platform.isIOS && !visible) return;
    // 上游 c36ebfc9e：播控锁定时不更新方向（非鸿蒙平台生效；鸿蒙不创建传感器监听）
    if (controlsLock.value) return;
    final isFullScreen = this.isFullScreen.value;
    if (checkIsAutoRotate &&
        param.isAutoRotate != true &&
        (!isFullScreen ||
            _isVertical ||
            deviceOrientation == .portraitUp ||
            deviceOrientation == .portraitDown)) {
      return;
    }
    switch (deviceOrientation) {
      case .portraitUp:
        if (!horizontalScreen && !_isVertical && isFullScreen) {
          if (!isManualFS) {
            // 自动进的全屏才跟随设备转回竖屏而退出；延迟确认，避免单帧误报
            _scheduleAutoExitFullScreen(deviceOrientation);
          }
        } else {
          _cancelAutoExitFs();
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        _cancelAutoExitFs();
        portraitDownMode();
      case .landscapeLeft:
        _cancelAutoExitFs();
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: deviceOrientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        _cancelAutoExitFs();
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: deviceOrientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  // 添加一个私有构造函数
  PlPlayerController._() {
    // 鸿蒙：屏幕方向由系统决定（含智感旋转），应用不再消费传感器方向做任何
    // 决策——不再设方向、不再按倾斜自动进/退全屏。这里只给 Android/iOS 保留。
    if (PlatformUtils.isMobile && !OS.isHarmony) {
      _orientationListener = NativeDeviceOrientationCommunicator()
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Pref.angleDegrees,
          )
          .listen(_onOrientationChanged);
    }

    if (!Accounts.heartbeat.isLogin || Pref.historyPause) {
      enableHeart = false;
    }

    if (autoPiP) {
      if (Platform.isAndroid) {
        if (DeviceUtils.sdkInt < 36) {
          Utils.channel.setMethodCallHandler((call) async {
            if (call.method == 'onUserLeaveHint') {
              if (playerStatus.isPlaying && _isCurrVideoPage) {
                enterPip();
              }
            }
          });
        } else {
          _isAutoEnterPip = true;
        }
      } else if (OS.isHarmony) {
        _isAutoEnterPip = true;
      } else if (Platform.isIOS && IOSPipHelper.isAvailable) {
        _isAutoEnterPip = true;
      }
    }
  }

  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    return (_instance ??= PlPlayerController._())
      ..isLive = isLive
      .._playerCount += 1;
  }

  bool _processing = false;
  bool get processing => _processing;

  // offline
  bool get isFileSource => dataSource is FileSource;

  // 初始化资源
  //
  // 播放器是全局单例，多个视频页共享同一实例。setDataSource 内部会异步
  // 创建 media_kit Player（_initPlayer）。若并发调用（如 preInitPlayer
  // 页面初始化进行中，另一个 autoPlay 页面又进入——autoPlay 分支不检查
  // processing），会同时创建多个 Player，后创建的覆盖先创建的，先创建的
  // 失去引用后永不释放，造成原生播放器与流监听泄漏。这里用 Future 队列
  // 将初始化串行化，保证同一时刻只有一个 _setDataSource 在执行。
  Future<void> setDataSource(
    DataSource dataSource, {
    required Object sourceOwner,
    required bool Function() isSourceCurrent,
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    // 当前片源画质，用于判断是否需要按 HDR 输出
    VideoQuality? quality,
  }) {
    return _playerQueue.run(
      () => _setDataSource(
        dataSource,
        isLive: isLive,
        autoplay: autoplay,
        seekTo: seekTo,
        speed: speed,
        width: width,
        height: height,
        duration: duration,
        isVertical: isVertical,
        aid: aid,
        bvid: bvid,
        cid: cid,
        epid: epid,
        seasonId: seasonId,
        pgcType: pgcType,
        videoType: videoType,
        sourceOwner: sourceOwner,
        isSourceCurrent: isSourceCurrent,
        onInit: onInit,
        volume: volume,
        autoFullScreenFlag: autoFullScreenFlag,
        quality: quality,
      ),
    );
  }

  Future<void> _setDataSource(
    DataSource dataSource, {
    required Object sourceOwner,
    required bool Function() isSourceCurrent,
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    // 当前片源画质，用于判断是否需要按 HDR 输出
    VideoQuality? quality,
  }) async {
    // 排队或异步创建播放器时，视频页可能已被覆盖。
    if (!isSourceCurrent() || _playerCount == 0) return;
    try {
      _processing = true;
      _dataSourceLoadSeq++;
      _playbackIntent.clearRequests();
      // 只有到达队头的任务才接管片源，避免排队时把上一页的 Player 当成自己的。
      this.sourceOwner = sourceOwner;
      final isSameMedia =
          !isLive &&
          !this.isLive &&
          bvid != null &&
          cid != null &&
          bvid == _bvid &&
          cid == this.cid;
      _resetAudioRevive();
      _resetStreamRetry();
      _lastValidPosition = isLive
          ? null
          : (seekTo ?? (isSameMedia ? _lastValidPosition : null));
      _volume = volume;
      this.isLive = isLive;
      _videoType = videoType ?? VideoType.ugc;
      this.width = width;
      this.height = height;
      this.dataSource = dataSource;
      _autoPlay = autoplay;
      // 初始化数据加载状态
      dataStatus.value = DataStatus.loading;
      // 后台播控切集不改变窗口方向，返回播放页时再同步。
      if (isVertical != null) this.isVertical = isVertical;
      _aid = aid;
      _bvid = bvid;
      this.cid = cid;
      _epid = epid;
      _seasonId = seasonId;
      _pgcType = pgcType;
      // 必须在创建 VideoController 之前赋值：输出方式（平台视图 / HDR 信令）
      // 在播放器初始化时就要确定。
      _hdrQuality = quality;
      if (!isLive && bvid != null && cid != null) {
        HarmonyChannel.holdContinuation(this);
      } else {
        HarmonyChannel.releaseContinuation(this);
      }

      if (showSeekPreview) {
        _clearPreview();
      }
      cancelLongPressTimer();
      if (_videoPlayerController != null &&
          _videoPlayerController!.state.playing) {
        await pause(notify: false);
      }

      if (_playerCount == 0 || !isSourceCurrent()) return;
      // 配置Player 音轨、字幕等等
      await _createVideoController(dataSource, seekTo, volume);

      if (_playerCount == 0) {
        _removeListeners();
        await _disposePlayerSafely(_videoPlayerController);
        _videoPlayerController = null;
        _videoControllerNotifier.value = null;
        return;
      }

      if (!isSourceCurrent()) return;
      updateDuration(duration ?? _videoPlayerController!.state.duration);
      position.value = buffered.value = seekTo?.inSeconds ?? 0;

      dataStatus.value = .loaded;

      if (autoFullScreenFlag && autoEnterFullScreen) {
        triggerFullScreen(status: true);
      }

      await _initializePlayer(isSourceCurrent);
      if (isSourceCurrent()) onInit?.call();
    } catch (err, stackTrace) {
      if (isSourceCurrent()) dataStatus.value = DataStatus.error;
      if (kDebugMode) {
        debugPrint(stackTrace.toString());
        debugPrint('plPlayer err:  $err');
      }
    } finally {
      if (dataStatus.loading) dataStatus.value = .none;
      _processing = false;
    }
  }

  String? shadersDirPath;
  Future<String> get copyShadersToExternalDirectory async {
    if (shadersDirPath != null) {
      return shadersDirPath!;
    }

    return shadersDirPath = await AssetUtils.getOrCopy(
      'assets/shaders',
      Assets.mpvAnime4KShaders.followedBy(Assets.mpvAnime4KShadersLite),
      path.join(appSupportDirPath, 'anime_shaders'),
    );
  }

  late final isAnim = _pgcType == 1 || _pgcType == 4;
  late final Rx<SuperResolutionType> superResolutionType =
      (isAnim ? Pref.superResolutionType : SuperResolutionType.disable).obs;
  Future<void> setShader([SuperResolutionType? type, NativePlayer? pp]) async {
    if (type == null) {
      type = superResolutionType.value;
    } else {
      superResolutionType.value = type;
      if (isAnim && !tempPlayerConf) {
        setting.put(SettingBoxKey.superResolutionType, type.index);
      }
    }
    pp ??= _videoPlayerController!.platform!.maybeAsNativePlayer;
    await pp.waitForPlayerInitialization;
    await pp.waitForVideoControllerInitializationIfAttached;
    switch (type) {
      case SuperResolutionType.disable:
        return pp.command(const ['change-list', 'glsl-shaders', 'clr', '']);
      case SuperResolutionType.efficiency:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShadersLite,
          ),
        ]);
      case SuperResolutionType.quality:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShaders,
          ),
        ]);
    }
  }

  Future<Player> _initPlayer(OhosOutput? output) async {
    assert(_videoPlayerController == null);
    // libmpv 未能加载时（系统库缺符号，见 services/media_kit_state.dart），
    // 再构造 Player 只会抛出一个语义不明的原生异常。这里直接给出可读原因，
    // 由上层 catch 落到 DataStatus.error，播放页显示「播放器不可用」。
    if (!mediaKitReady) {
      throw StateError('播放器组件未能初始化（libmpv 加载失败）');
    }
    final opt = {
      'video-sync': Pref.videoSync,
      if (Platform.isAndroid) 'ao': Pref.audioOutput,
      'stream-lavf-o': 'reconnect=1',
      'volume':
          (PlatformUtils.isMobile ? Pref.playerVolume : volume.value * 100)
              .toString(),
      // 鸿蒙 media_kit fork 未内置 volume-max（上游换 fork 后删除了这项）
      'volume-max': kMaxVolume.toString(),
      // 按设定峰值色调映射时测量片源的实际峰值，盖掉 media-kit 默认的 no
      if (OhosHdrOutput.measuresPeak(output)) 'hdr-compute-peak': 'yes',
    };
    final autosync = Pref.autosync;
    if (autosync != '0') {
      opt['autosync'] = autosync;
    }

    final player = Player(
      configuration: const PlayerConfiguration(
        logLevel: kDebugMode ? .warn : .error,
      ),
    );

    final pp = player.platform!.maybeAsNativePlayer;
    for (var o in opt.entries) {
      pp.setProperty(o.key, o.value);
    }

    assert(videoController == null);

    _videoControllerNotifier.value = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hwdec != null,
        androidAttachSurfaceAfterVideoParameters: false,
        hwdec: hwdec,
        usePlatformView: output?.platformView ?? false,
        ohosHdrMode: output?.hdrMode,
        ohosHdrTargetPeak: output?.targetPeak,
      ),
    );
    // await player.setAudioTrack(.auto());

    if (Platform.isAndroid) {
      // Avoid sizing the surface using mpv's idle window between media loads.
      pp.setProperty('force-window', 'no');
    }

    _startListeners(player.platform!.maybeAsNativePlayer);

    return player;
  }

  Map<String, String>? _buffer;
  Map<String, String> get buffer =>
      _buffer ??= Pref.initBuffer(_playbackSpeed.value);
  Map<String, String>? _liveBuffer;
  Map<String, String> get liveBuffer => _liveBuffer ??= Pref.initLiveBuffer();

  // 配置播放器
  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume, {
    // 渲染路径重建是同一个片源接着播，屏上的弹幕和心跳进度都要留着
    bool isRebuild = false,
  }) async {
    isBuffering.value = false;
    if (!isRebuild) {
      _heartDuration = 0;
      danmakuController?.clear();
    }

    var player = _videoPlayerController;

    // 仅同一片源进出画中画时借用临时纹理，换源时恢复常规输出。
    if (player != null &&
        (isRebuild ||
            _pipTexture.value != null ||
            _appliedOutput != _ohosOutput)) {
      _removeListeners();
      _videoPlayerController = null;
      _videoControllerNotifier.value = null;
      await _disposePlayerSafely(player);
      player = null;
      if (_playerCount == 0) return;
    }

    if (player == null) {
      final output = _ohosOutput;
      _appliedOutput = output;
      player = await _initPlayer(output);
      if (_playerCount == 0) {
        _removeListeners();
        await _disposePlayerSafely(player);
        player = null;
        _videoControllerNotifier.value = null;
        return;
      }
      _videoPlayerController = player;
      if (isAnim && superResolutionType.value != .disable) {
        await setShader();
      }
    }

    final media = await _buildPlaybackMedia(
      player,
      dataSource: dataSource,
      start: seekTo,
      volume: volume ?? _volume,
    );

    assert(!isLive || seekTo == null);
    await player.open(
      media,
      play: false,
    );
  }

  Future<Media> _buildPlaybackMedia(
    Player player, {
    required DataSource dataSource,
    required Duration? start,
    Volume? volume,
  }) async {
    final Map<String, String> extras = {};

    if (dataSource is FileSource) {
      extras['cache'] = 'no';
    } else if (isLive) {
      extras.addAll(liveBuffer);
    } else {
      extras.addAll(buffer);
    }

    final nativePlayer = player.platform!.maybeAsNativePlayer;
    String video = dataSource.videoSource;
    if (dataSource.audioSource case final audio? when audio.isNotEmpty) {
      if (onlyPlayAudio.value) {
        video = audio;
        await nativePlayer.setProperty('audio-files', '');
      } else {
        final audioUri = Platform.isWindows
            ? audio.replaceAll(';', '\\;')
            : audio.replaceAll(':', '\\:');
        extras['audio-files'] = audioUri;
        await nativePlayer.setProperty('audio-files', audioUri);
      }
      audioFilterExtras(volume, map: extras);
    } else {
      // 修复 Bug：从视频页返回直播间或切到无独立音轨源时，主动清空持久化在复用
      // Player 实例上的 audio-files，防止旧视频的外挂音轨继续播放。
      await nativePlayer.setProperty('audio-files', '');
    }

    return Media(
      video,
      httpHeaders: const {
        'user-agent': BrowserUa.pc,
        'referer': HttpString.baseUrl,
      },
      start: isLive ? null : start,
      extras: extras.isEmpty ? null : extras,
    );
  }

  Future<bool?> refreshPlayer({bool? play}) async {
    if (dataSource is FileSource) {
      return null;
    }
    final player = _videoPlayerController;
    if (player == null) {
      // SmartDialog.showToast('视频播放器为空，请重新进入本页面');
      return false;
    }
    if (dataSource.videoSource.isNullOrEmpty) {
      SmartDialog.showToast('视频源为空，请重新进入本页面');
      return false;
    }
    if (!isLive && dataSource.audioSource == null) {
      SmartDialog.showToast('音频源为空');
    }
    final livePosMs = positionInMilliseconds;
    final resumePos = isLive
        ? null
        : (livePosMs > 0
              ? Duration(milliseconds: livePosMs)
              : (_lastValidPosition ??
                    (position.value > 0
                        ? Duration(seconds: position.value)
                        : null)));
    if (resumePos != null && resumePos > Duration.zero) {
      _lastValidPosition = resumePos;
    }
    _recoveryBaselinePosMs = null;
    final media = await _buildPlaybackMedia(
      player,
      dataSource: dataSource,
      start: resumePos,
      volume: _volume,
    );
    final shouldPlay = play ?? !_pauseRequestedByApp;
    _isRefreshingPlayer = true;
    try {
      await player.open(
        media,
        play: shouldPlay,
      );
    } finally {
      _isRefreshingPlayer = false;
    }
    return true;
  }

  // 开始播放
  Future<void> _initializePlayer(bool Function() isSourceCurrent) async {
    if (_instance == null) return;
    // 设置倍速
    if (_videoPlayerController != null) {
      final speed = isLive ? 1.0 : playbackSpeed;
      if (_videoPlayerController!.state.rate != speed) {
        await setPlaybackSpeed(speed);
      }
    }
    if (!isSourceCurrent()) return;
    _initVideoFit();

    // 自动播放
    if (_autoPlay) {
      playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(
      const Duration(milliseconds: 500),
      _stopWakeLock,
    );
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _stopWakeLock() {
    WakelockPlus.disable();
    _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position: position ?? _videoPlayerController!.state.position,
      speed: playbackSpeed,
      debugLabel: debugLabel,
    );
    _updateIOSPip(position);
  }

  /// 播放事件监听
  void _startListeners(NativePlayer player) {
    assert(_subscriptions == null);
    if (OS.isHarmony) {
      _startStallWatchdog();
      Floating().onPipAction = _onPipAction;
      // isPipMode 是普通 bool，build 读它不产生依赖；PiP 结束时若窗口尺寸
      // 恰好没变（如画中画期间从应用栏以小窗打开 app），没有任何重建时机，
      // 页面会冻结在画中画布局。用回调驱动 pipModeRx，页面据此重建。
      Floating().onPipModeChanged = _onPipModeChanged;
      pipModeRx.value = Floating().isPipMode;
    }
    final stream = player.stream;
    _subscriptions = [
      // 播放中改了「匹配视频亮度」或峰值亮度也要生效：与当前播放器的输出
      // 不一致时重建播放器，进度和播放状态都保留。
      if (OS.isHarmony)
        for (final key in const [
          SettingBoxKey.hdrMatchVideoPeak,
          SettingBoxKey.hdrPeakNits,
        ])
          GStorage.setting
              .watch(key: key)
              .listen((_) => unawaited(_playerQueue.requestRebuild())),

      /// playing
      stream.playing.listen((bool playing) {
        // 不把切换输出或 open(play: false) 的瞬时暂停发给系统媒体会话。
        if (!playing && _playbackIntent.wantsPlay && !player.state.completed) {
          return;
        }
        if (playing) {
          playerStatus = .playing;
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();
          // 注意：不能在 playing == true 瞬间清零 _resetStreamRetry()。
          // media_kit 的 open(play: true) 在真正发起网络连接前就会同步推送
          // playing = true，在此处清零会导致每次 refreshPlayer() 刚调用就把
          // _streamRetryAttempts 与退避计时抹掉，永远卡在 attempt 1 无法退避或换签名。
          // 真正的恢复清零放到 stream.position 确认画面进度实际推进后执行。

          if (_isAutoEnterPip) {
            if (_isCurrVideoPage) {
              enterPip(isAuto: true);
            } else {
              _disableAutoEnterPip();
            }
          }
        } else {
          // 鸿蒙：退后台引发的暂停不取消自动画中画，否则该取消操作会与系统
          // 自动小窗的启动赛跑，导致自动小窗时灵时不灵（Android 的 PiP
          // auto-enter 与离开手势原子执行，无此问题）。仅在应用处于前台
          // （用户主动暂停）时才取消。
          if (!OS.isHarmony ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed) {
            _disableAutoEnterPip();
          }
          playerStatus = .paused;
          // 鸿蒙：进入画中画的退后台过程中，系统会直接把 mpv 置为暂停
          //（应用层无任何 pause 调用，插桩证实；auto-start 武装与否均如此）。
          // 画中画窗口可见即应继续播放，且普通 play() 即可恢复（等效于
          // 用户按面板播放键），这里自动补上。_pauseRequestedByApp 排除
          // 用户/业务暂停，频率闸防止与系统拉锯。
          if (OS.isHarmony &&
              !_playbackIntent.switching &&
              !_pauseRequestedByApp &&
              isPipMode &&
              !(videoPlayerController?.state.completed ?? false) &&
              _pipAutoResumeAllowed()) {
            play();
          }

          _startWakeLockTimer();
          _updateIOSPip();
        }
        if (OS.isHarmony) {
          // 同步鸿蒙小窗控制面板的播放/暂停图标
          Floating().updatePipControlStatus(playing: playing);
        }

        for (final element in _statusListeners) {
          element(playing ? .playing : .paused);
        }

        final seconds = videoPlayerController!.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (completed) {
          _playbackIntent.clearRequests();
          playerStatus = .completed;
          _startWakeLockTimer();

          for (final element in _statusListeners) {
            element(.completed);
          }

          makeHeartBeat(-1, type: .completed);
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        // refreshPlayer -> player.open 内部会先执行 stop(open: true) 并推送一次 0，
        // 若当前带有非零续播进度，忽略这次合成的归零事件，避免 UI 闪回 00:00、
        // 误写 0s 心跳以及冲掉页面的 playedTime。
        if ((_isRefreshingPlayer || _playbackIntent.switching) &&
            position == Duration.zero &&
            (_lastValidPosition?.inMilliseconds ?? 0) > 0) {
          return;
        }
        _onPositionForRecovery(position);

        final posInSeconds = position.inSeconds;

        if (posInSeconds != this.position.value) {
          if (posInSeconds == 0 && playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }

          this.position.value = posInSeconds;

          makeHeartBeat(posInSeconds);
        }

        for (final element in _positionListeners) {
          element(position);
        }
      }),
      stream.duration.listen((Duration duration) {
        if (_playbackIntent.switching && duration == Duration.zero) return;
        updateDuration(duration);
        _updateIOSPip();
      }),
      stream.buffer.listen((Duration buffer) {
        buffered.value = buffer.inSeconds;
      }),
      stream.buffering.listen((bool buffering) {
        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          _stopWakeLockTimer();
          _updatePlaybackState();
        }
      }),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (log.level == 'error' || log.level == 'fatal') {
            Utils.reportError('${log.level}: ${log.prefix}: ${log.text}', null);
          } else {
            debugPrint(log.toString());
          }
        })),
      stream.error.listen((String event) {
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          return;
        }
        // 外挂音轨打不开：画面可能完全正常，只是没有声音（弱网下最常见）。
        // 单独处理，只重挂音轨，不动画面。
        if (_isExternalAudioOpenFailure(event)) {
          _scheduleAudioRevive();
          return;
        }
        if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器, $event，可能会切换至软解');
          return;
        }
        if (event.contains('Invalid NAL unit size') ||
            event.contains('Error splitting the input into NAL') ||
            event.contains('Stream ends prematurely')) {
          Utils.reportError(event);
          _scheduleStreamRecover();
          return;
        }
        // 视频流打不开 / TCP 读失败：重开整条播放源。
        if (_isStreamOpenFailure(event)) {
          _scheduleStreamRecover();
          return;
        }
        if (!onlyPlayAudio.value) {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          Utils.reportError(event);
          // SmartDialog.showToast('视频加载错误, $event');
        }
      }),
    ];
  }

  /// 是否为"外挂音轨打开失败"。
  ///
  /// mpv 对外部音轨失败单独报这一条，和视频流失败同格式但语义完全不同：
  /// 画面可以完全正常，只是没有声音。必须在校验 [DataSource.audioSource]
  /// 之后才认，否则会把视频流失败误当成音频问题去重挂音轨。
  bool _isExternalAudioOpenFailure(String event) {
    if (isLive || onlyPlayAudio.value || dataSource.audioSource.isNullOrEmpty) {
      return false;
    }
    if (event.startsWith("Can not open external file")) return true;
    // 弱网下更常见的是这条：连接层直接失败，mpv 不区分外部音轨与主文件。
    // 只有确认音频源存在、且事件里出现的正是这条音频 URL 时才认。
    return event.startsWith("Failed to open") &&
        dataSource.audioSource!.isNotEmpty &&
        event.contains(dataSource.audioSource!.split('?').first);
  }

  /// 是否为"视频流/主文件打开失败"，需要重开整条播放源。
  bool _isStreamOpenFailure(String event) =>
      event.startsWith("Failed to open https://") ||
      event.startsWith("Can not open external file https://") ||
      //tcp: ffurl_read returned 0xdfb9b0bb
      //tcp: ffurl_read returned 0xffffff99
      event.startsWith('tcp: ffurl_read returned ');

  void _armStreamRecoverTimer(Duration delay, int stallPosMs) {
    _streamRetryTimer?.cancel();
    _streamRetryStallPositionMs = stallPosMs;
    _streamRetryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () {
        _streamRetryTimer = null;
        unawaited(_recoverStream());
      },
    );
  }

  /// 视频流异常时的恢复调度（见 [_streamRetryAttempts] 字段注释）。
  ///
  /// 首次收到错误事件时必须先留出 [_streamRetryInitialDelay]（3s）观察期：
  /// 正常播放期间 CDN 关闭空闲 Keep-Alive 连接也会打印 `tcp: ffurl_read returned ...`
  /// 或 `Stream ends prematurely`，但 mpv 已开启 `stream-lavf-o: reconnect=1`
  /// 且缓冲区通常仍有充足余量，0ms 立即重开会直接销毁已缓存内容造成卡顿。
  void _scheduleStreamRecover() {
    if (_streamRetryTimer != null) return;
    if (_videoPlayerController == null ||
        _playerCount == 0 ||
        _processing ||
        _isRefreshingPlayer ||
        dataSource is FileSource ||
        _pauseRequestedByApp ||
        _audioInterrupted) {
      return;
    }
    final now = DateTime.now();
    final nextAt = _streamRetryNextAt;
    final delay = nextAt == null
        ? _streamRetryInitialDelay
        : nextAt.difference(now);
    _armStreamRecoverTimer(delay, positionInMilliseconds);
  }

  /// 进度实际推进时确认播放恢复，清零连续失败计数。
  void _onPositionForRecovery(Duration position) {
    final posMs = position.inMilliseconds;
    if (posMs > 0 && !isLive) {
      _lastValidPosition = position;
    }
    if (!playerStatus.isPlaying || isBuffering.value || posMs <= 0) {
      return;
    }
    if (_streamRetryAttempts > 0 || _audioReviveAttempts > 0) {
      final baseline = _recoveryBaselinePosMs;
      if (baseline == null || posMs < baseline) {
        _recoveryBaselinePosMs = posMs;
      } else if (posMs - baseline >= _recoveryConfirmAdvanceMs) {
        _resetStreamRetry();
        _audioReviveAttempts = 0;
        _audioReviveNextAt = null;
      }
    }
  }

  /// 清理流重开定时器与连续失败计数。
  void _resetStreamRetry() {
    _streamRetryTimer?.cancel();
    _streamRetryTimer = null;
    _streamRetryNextAt = null;
    _streamRetryAttempts = 0;
    _streamRetryStallPositionMs = null;
    _recoveryBaselinePosMs = null;
  }

  void _resetAudioRevive() {
    _audioReviveTimer?.cancel();
    _audioReviveTimer = null;
    _audioReviveAttempts = 0;
    _audioReviveNextAt = null;
  }

  /// 观察期结束后核实播放器是否真的卡死，避免误杀仍在平滑播放或已暂停/已播完的视频。
  bool _shouldProceedWithStreamRecover() {
    if (_videoPlayerController == null ||
        _playerCount == 0 ||
        _processing ||
        dataSource is FileSource) {
      return false;
    }
    if (_pauseRequestedByApp || _audioInterrupted) {
      _resetStreamRetry();
      return false;
    }
    final currentPosMs = positionInMilliseconds;
    if (!isLive) {
      final durMs = durationInMilliseconds;
      // 接近片尾的自然播完不算网络卡死；但远未到片尾的提前假 EOF（连续读失败导致）仍允许恢复
      if (playerStatus.isCompleted &&
          durMs > 0 &&
          currentPosMs >= durMs - 3000) {
        _resetStreamRetry();
        return false;
      }
      if (!playerStatus.isPlaying && !playerStatus.isCompleted) {
        _resetStreamRetry();
        return false;
      }
    } else if (!playerStatus.isPlaying) {
      _resetStreamRetry();
      return false;
    }

    final stallPosMs = _streamRetryStallPositionMs;
    final progressed = stallPosMs != null && currentPosMs > stallPosMs;
    if (progressed) {
      if (!isBuffering.value) {
        // 观察期内画面仍在正常推进且未卡缓冲：后台重连已自愈或缓存充足，直接忽略本次错误
        _resetStreamRetry();
        return false;
      }
      // 错误发生后先把剩余小段缓存播完才进入卡缓冲：以当前停滞点再观察一个窗口，暂不计入失败次数
      _armStreamRecoverTimer(_streamRetryInitialDelay, currentPosMs);
      return false;
    }
    return true;
  }

  /// 重新打开整条播放源。直播与点播共用，点播会从当前进度续播。
  Future<void> _recoverStream() async {
    if (!_shouldProceedWithStreamRecover()) return;
    _streamRetryAttempts++;
    // 直播没有可续播的进度，且换流靠同一通道即可，始终走快速段。
    final fast = isLive || _streamRetryAttempts <= _streamRetryFastAttempts;
    if (kDebugMode) {
      debugPrint(
        '[stream-recover] reopening (attempt $_streamRetryAttempts, '
        '${fast ? 'cache-url' : 'refresh-playurl'})',
      );
    }
    if (_streamRetryAttempts == 1 && !isLive) {
      SmartDialog.showToast(
        '视频链接打开失败，重试中',
        displayTime: const Duration(milliseconds: 800),
      );
    }
    // 先设退避再做动作：refreshPlayer() 失败时只返回 false、不抛异常，
    // 把退避写在 catch 里等于失败路径永远不退避。
    _streamRetryNextAt = DateTime.now().add(
      fast
          ? _streamRetryFastBackoff(_streamRetryAttempts)
          : _streamRetrySlowInterval,
    );
    if (fast) {
      try {
        await refreshPlayer(play: !_pauseRequestedByApp);
      } catch (e) {
        if (kDebugMode) debugPrint('[stream-recover] refresh failed: $e');
      }
    } else {
      // 缓存 URL 已反复失败：改由页面重新请求 playurl 换新签名。
      // 切网或超时后旧签名的 deadline/upsig 可能已失效，重放旧 URL 只会继续失败。
      final reloaded = await _requestStreamReload();
      // 持续断网时 playurl 请求本身会失败，不会触发新的 player.open 与 mpv 错误事件；
      // 按慢速间隔主动续挂下一次重试，待网络恢复后即可自动拉起。
      if (!reloaded &&
          _videoPlayerController != null &&
          _playerCount > 0 &&
          !_pauseRequestedByApp) {
        _scheduleStreamRecover();
      }
    }
  }

  /// 请求页面控制器重新取流（换新签名），返回是否成功触发了新的 setDataSource。
  ///
  /// sourceOwner 是当前持有播放器的页面控制器（视频页提供 queryVideoUrl），
  /// 用 dynamic 调用以免播放器层反向依赖页面层。
  Future<bool> _requestStreamReload() async {
    final owner = sourceOwner;
    if (owner == null) return false;
    final seqBefore = _dataSourceLoadSeq;
    try {
      if (!isLive &&
          _lastValidPosition != null &&
          _lastValidPosition! > Duration.zero) {
        final dynamic dynOwner = owner;
        if (dynOwner.playedTime == null ||
            dynOwner.playedTime == Duration.zero) {
          dynOwner.playedTime = _lastValidPosition;
        }
      }
      final res = (owner as dynamic).queryVideoUrl(fromReset: true);
      if (res is Future) {
        await res;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[stream-recover] reload request failed: $e');
      return false;
    }
    return _dataSourceLoadSeq != seqBefore;
  }

  /// 快速段退避：2.5s、5s、10s
  static Duration _streamRetryFastBackoff(int attempt) {
    final shift = (attempt - 1).clamp(0, 2);
    return _streamRetryFastBase * (1 << shift);
  }

  /// 外挂音轨打开失败后的重挂调度（见 [_audioReviveAttempts] 字段注释）。
  ///
  /// 事件驱动，不轮询：只有 mpv 明确报出音轨打开失败才走到这里。用缓存 URL
  /// 先试，仍失败则按 2/4/8… 秒退避重试，超过上限放弃——弱网下这条 URL
  /// 往往在链路恢复后就能打开，退避正好给网络留出恢复时间。
  void _scheduleAudioRevive() {
    if (!OS.isHarmony) return;
    if (_audioReviveTimer != null) return;
    if (_audioReviveAttempts >= _maxAudioReviveAttempts) return;
    final now = DateTime.now();
    final nextAt = _audioReviveNextAt;
    final delay = nextAt == null ? Duration.zero : nextAt.difference(now);
    _audioReviveTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () {
        _audioReviveTimer = null;
        unawaited(_reviveExternalAudio());
      },
    );
  }

  /// 重新挂载外挂音轨并选中。
  Future<void> _reviveExternalAudio() async {
    final p = _videoPlayerController?.platform?.maybeAsNativePlayer;
    if (p == null || p.disposed) return;
    final uri = dataSource.audioSource;
    if (uri.isNullOrEmpty) return;
    _audioReviveAttempts++;
    if (kDebugMode) {
      debugPrint(
        '[audio-revive] external audio lost, re-adding '
        '(attempt $_audioReviveAttempts/$_maxAudioReviveAttempts)',
      );
    }
    try {
      await p.command(['audio-add', uri!, 'select', 'external', 'auto']);
      // 挂上即可，成功与否由下一次失败事件决定，不在这里轮询校验。
      _audioReviveNextAt = null;
    } catch (e) {
      _audioReviveNextAt = DateTime.now().add(
        _audioReviveBackoff(_audioReviveAttempts),
      );
      if (kDebugMode) debugPrint('[audio-revive] failed: $e');
    }
  }

  /// 重挂外挂音轨的退避间隔：2s、4s、8s…，上限 30s
  static Duration _audioReviveBackoff(int attempt) {
    final shift = (attempt - 1).clamp(0, 4);
    final seconds = 2 << shift;
    return Duration(seconds: seconds > 30 ? 30 : seconds);
  }

  /// 移除事件监听
  void _removeListeners() {
    _stallWatchdog?.cancel();
    _stallWatchdog = null;
    _resetAudioRevive();
    _resetStreamRetry();
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  void _onPipModeChanged(bool active) {
    pipModeRx.value = active;
    if (active) resumeFromBackground();
    unawaited(_playerQueue.requestRebuild());
  }

  /// 鸿蒙小窗控制面板按钮回调（floating 插件转发 controlPanelActionEvent）
  void _onPipAction(String event, int? status) {
    switch (event) {
      case 'playbackStateChanged':
        // status: 1=请求播放，0=请求暂停；缺省时按当前状态取反
        final wantPlay = status == null ? !_intendsToPlay : status == 1;
        if (wantPlay) {
          play();
        } else {
          pause();
        }
      case 'fastForward':
        onForward(fastForBackwardDuration);
      case 'fastBackward':
        onBackward(fastForBackwardDuration);
    }
  }

  /// 鸿蒙音频打断兜底检测（见 _stallWatchdog 字段注释）
  void _startStallWatchdog() {
    _stallWatchdog?.cancel();
    _stallLastPosition = null;
    _stallTicks = 0;
    _stallWatchdog = Timer.periodic(const Duration(milliseconds: 1200), (_) {
      if (!playerStatus.isPlaying ||
          _playbackIntent.switching ||
          isBuffering.value ||
          positionInMilliseconds == 0) {
        _stallTicks = 0;
        _stallLastPosition = null;
        return;
      }
      if (positionInMilliseconds == _stallLastPosition) {
        _stallTicks++;
        // 连续约 2.4s 声称播放中却毫无进展：音频输出已被系统暂停。
        // 同步为暂停态，让按钮显示"播放"，恢复逻辑见 play()。
        if (_stallTicks >= 2) {
          _stallTicks = 0;
          _stallLastPosition = null;
          _audioInterrupted = true;
          pause(isInterrupt: true);
        }
      } else {
        _stallTicks = 0;
        _stallLastPosition = positionInMilliseconds;
      }
    });
  }

  /// 跳转至指定位置
  Future<void> seekTo(Duration position) async {
    if (_playerCount == 0) return;

    if (!isLive) {
      _lastValidPosition = position;
    }
    if (_streamRetryStallPositionMs != null) {
      _streamRetryStallPositionMs = position.inMilliseconds;
    }
    _recoveryBaselinePosMs = null;
    _heartDuration = position.inSeconds;

    danmakuController?.clear();
    try {
      await _videoPlayerController?.seek(position);
      _updateIOSPip(position);
    } catch (e) {
      if (kDebugMode) debugPrint('seek failed: $e');
    }
  }

  /// 设置倍速
  Future<void> setPlaybackSpeed(double speed) async {
    lastPlaybackSpeed = playbackSpeed;

    if (speed == _videoPlayerController?.state.rate) return;

    await _setRate(speed);
    if (!isLive) _playbackSpeed.value = speed;
    _updatePlaybackState();
    if (danmakuController != null) {
      try {
        danmakuController?.updateOption(
          danmakuController!.option.copyWith(
            duration: DanmakuOptions.danmakuDuration / speed,
            staticDuration: DanmakuOptions.danmakuStaticDuration / speed,
          ),
        );
      } catch (_) {}
    }
  }

  Future<void> _setRate(double speed) async {
    if (playerDisposed) return;
    try {
      await _videoPlayerController?.setRate(speed);
    } catch (e) {
      if (kDebugMode) debugPrint('setRate failed: $e');
    }
  }

  /// 播放视频
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    if (_playerCount > 0 && _playbackIntent.switching) {
      // 重建途中旧播放器可能已经销毁。让队尾对同一页面的新输出执行请求。
      ++_playbackRevision;
      _playbackIntent.requestPlay();
      return;
    }
    final player = _videoPlayerController;
    if (_playerCount == 0 || player == null || playerDisposed) return;
    // 重播 seek、抢音频焦点期间，暂停、换源或 HDR 重建都可能先完成。
    final revision = ++_playbackRevision;
    final source = _dataSourceLoadSeq;
    bool isCurrent() =>
        revision == _playbackRevision &&
        source == _dataSourceLoadSeq &&
        _playerCount > 0 &&
        identical(_videoPlayerController, player) &&
        !playerDisposed;
    _playbackIntent.requestPlay();
    // 播放时自动隐藏控制条
    controls = !hideControls;
    // repeat为true，将从头播放
    if (repeat) {
      await seekTo(Duration.zero);
      if (!isCurrent()) return;
    }

    // 鸿蒙：被系统打断后 mpv 的音频渲染器已被暂停且 mpv 自身无感知，
    // 单纯解除暂停不会恢复。先重新激活音频会话抢回焦点（暂停其他 app 的
    // 音频），再用 ao-reload 重建音频输出，让新渲染器以新焦点启动。
    if (_audioInterrupted) {
      try {
        await audioSessionHandler?.setActive(true);
      } catch (_) {}
      if (!isCurrent()) return;
      _audioInterrupted = false;
      try {
        await player.platform?.maybeAsNativePlayer.command(
          const ['ao-reload'],
        );
      } catch (_) {}
      if (!isCurrent()) return;
    }

    try {
      await player.play();
    } catch (e) {
      // 播放器可能在 seek/音频重建的 await 期间被销毁
      if (isCurrent()) _playbackIntent.clearRequests();
      if (kDebugMode) debugPrint('play failed: $e');
      return;
    }

    if (!isCurrent()) return;
    audioSessionHandler?.setActive(true);

    playerStatus = .playing;
  }

  /// 暂停播放
  /// 应用层是否主动发起了当前这次暂停。用于区分"系统在进入画中画的退后台
  /// 过程中直接把 mpv 置为暂停"（Dart 层无任何 pause 调用，需要自动恢复）
  /// 与用户/业务发起的正常暂停。
  bool get _pauseRequestedByApp => _playbackIntent.pausedByApp;
  bool get _intendsToPlay => _playbackIntent.switching
      ? _playbackIntent.wantsPlay
      : playerStatus.isPlaying;
  bool get canResumeInBackground =>
      !_pauseRequestedByApp &&
      !_playbackIntent.switching &&
      !_processing &&
      !playerStatus.isCompleted;

  /// 系统可能先发 paused，再通知进入画中画。只撤回生命周期触发的暂停，
  /// 后到的面板暂停、音频打断和播放完成都必须优先。
  void pauseForBackground() {
    if (!_pauseRequestedByApp &&
        (_playbackIntent.wantsPlay ||
            (_videoPlayerController?.state.playing ?? false))) {
      unawaited(pause(forBackground: true));
    }
  }

  void resumeFromBackground() {
    if (_playbackIntent.pausedForBackground) unawaited(play());
  }

  int _pipAutoResumeCount = 0;
  DateTime? _pipAutoResumeWindowStart;

  /// 生命周期回调的补偿入口：处于画中画且播放被系统静默暂停（而非应用
  /// 主动暂停）时自动续播。覆盖"系统暂停发生在 isPipMode 置位之前"的
  /// 时序——彼时 stream.playing 监听里的自动续播不满足条件，只能靠随后
  /// 到达的生命周期事件（floating 插件会在 PiP 启动后补发 inactive）触发。
  void autoResumeInPipIfNeeded() {
    if (OS.isHarmony &&
        canResumeInBackground &&
        isPipMode &&
        !playerStatus.isPlaying &&
        !(videoPlayerController?.state.completed ?? false) &&
        _pipAutoResumeAllowed()) {
      play();
    }
  }

  /// 限制画中画内自动续播的频率，防止与系统的强制暂停陷入拉锯。
  bool _pipAutoResumeAllowed() {
    final now = DateTime.now();
    if (_pipAutoResumeWindowStart == null ||
        now.difference(_pipAutoResumeWindowStart!) >
            const Duration(seconds: 10)) {
      _pipAutoResumeWindowStart = now;
      _pipAutoResumeCount = 0;
    }
    return ++_pipAutoResumeCount <= 3;
  }

  Future<void> pause({
    bool notify = true,
    bool isInterrupt = false,
    bool forBackground = false,
  }) async {
    final revision = ++_playbackRevision;
    _playbackIntent.requestPause(forBackground: forBackground);
    // 播放器可能在异步链路中被销毁（media_kit 会抛 [Player] has been disposed）
    try {
      await _videoPlayerController?.pause();
    } catch (e) {
      if (kDebugMode) debugPrint('pause failed: $e');
    }
    if (revision != _playbackRevision) return;
    playerStatus = .paused;

    // 主动暂停时让出音频焦点
    if (!isInterrupt) {
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value && !tripling) {
        controls = false;
      }
      _timer = null;
    });
  }

  void onSeekStart(int seekFrom) {
    seekPosition.value = seekFrom;
    isSeeking.value = true;
  }

  void onSeekEnd() {
    if (showSeekPreview) {
      showPreview.value = false;
    }
    hasToasted = false;
    isSeeking.value = false;
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;

  final double maxVolume = PlatformUtils.isDesktop ? Pref.maxVolume : 1.0;
  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    try {
      if (PlatformUtils.isDesktop) {
        await _videoPlayerController!.setVolume(volume * 100);
        actualVolume.value = volume;
      } else {
        FlutterVolumeController.updateShowSystemUI(false);
        await FlutterVolumeController.setVolume(volume);
        FlutterVolumeController.getVolume().then(
          (value) => actualVolume.value = value ?? actualVolume.value,
        );
      }
      this.volume.value = volume;
    } catch (err) {
      if (kDebugMode) debugPrint(err.toString());
    }
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
      }
    });
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    video.put(VideoBoxKey.cacheVideoFit, value.index);
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    if (_prefFit == .fill && _isVertical) {
      videoFit.value = .contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  /// 设置后台播放
  void setBackgroundPlay(bool val) {
    videoPlayerServiceHandler?.enableBackgroundPlay = val;
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  set controls(bool visible) {
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;

  /// 长按倍速的上下界，避免自定义系数把速率放到 mpv 无法处理的区间
  static const double _minLongPressSpeed = 0.25;
  static const double _maxLongPressSpeed = 10.0;

  /// 进入长按前的播放速度，松手后恢复到它
  double? _longPressRestoreSpeed;

  /// 「x 倍速中」提示所显示的速度。只在进入长按时写入，松手后保持不变，
  /// 这样提示条 150ms 淡出期间不会闪回已恢复的原速。
  late final RxDouble longPressDisplaySpeed = longPressSpeed.obs;

  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val) async {
    if (isLive) {
      return;
    }
    if (controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        _longPressRestoreSpeed = playbackSpeed;
        final targetSpeed = enableAutoLongPressSpeed
            ? (playbackSpeed * longPressSpeedFactor).clamp(
                _minLongPressSpeed,
                _maxLongPressSpeed,
              )
            : longPressSpeed;
        longPressDisplaySpeed.value = targetSpeed;
        longPressStatus.value = val;
        HapticFeedback.lightImpact();
        await setPlaybackSpeed(targetSpeed);
      }
    } else {
      longPressStatus.value = val;
      final restoreSpeed = _longPressRestoreSpeed ?? lastPlaybackSpeed;
      _longPressRestoreSpeed = null;
      await setPlaybackSpeed(restoreSpeed);
    }
  }

  bool get isCompleted {
    // The overlay can rebuild before the native player exists or after disposal.
    final player = _videoPlayerController;
    if (player == null || playerDisposed) return false;
    return player.state.completed ||
        (durationInMilliseconds > 0 &&
            durationInMilliseconds - player.state.position.inMilliseconds <=
                50);
  }

  void toggleDanmaku() {
    final newVal = !enableShowDanmakuAdaptive.value;
    enableShowDanmakuAdaptive.value = newVal;
    if (!tempPlayerConf) {
      setting.put(
        isLive
            ? SettingBoxKey.enableShowLiveDanmaku
            : SettingBoxKey.enableShowDanmaku,
        newVal,
      );
    }
  }

  // 双击播放、暂停
  Future<void> onDoubleTapCenter() async {
    if (_playbackIntent.switching) {
      return _intendsToPlay ? pause() : play(hideControls: false);
    }
    final player = _videoPlayerController;
    if (player == null || playerDisposed) return;
    if (!isLive && isCompleted) {
      await play(repeat: true, hideControls: false);
    } else if (player.state.playing) {
      await pause();
    } else {
      await play(hideControls: false);
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position - duration);
  }

  void multiBackwardStart([_]) {
    isSeeking.value = true;
    seekPosition.value = max(
      0,
      seekPosition.value - fastForBackwardInSeconds,
    );
  }

  void multiBackwardEnd() {
    if (isSeeking.value) {
      isSeeking.value = false;
      onForwardBackward(Duration(seconds: seekPosition.value));
    } else {
      onBackward(fastForBackwardDuration);
    }
  }

  void onForwardBackward(Duration duration) {
    seekTo(
      duration.clamp(Duration.zero, videoPlayerController!.state.duration),
    ).whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
    if (!OS.isHarmony) return;

    // 全屏状态同步给方向策略：它是「是否全屏」的唯一来源，路由叠加/回退时
    // 也能据此恢复正确策略。
    unawaited(OrientationPolicy.setFullScreen(val));
    if (!val) {
      HarmonyChannel.onLandscapeOrMiniWindowChange(false, null); // 非横屏
    } else if (!isVertical) {
      HarmonyChannel.onLandscapeOrMiniWindowChange(true, null); // 横屏
    }
  }

  double screenRatio = 0.0;
  bool isManualFS = true;

  /// 最近一次退出全屏的时间。鸿蒙部分机型开启旋转锁定后，会被 childWhenDisabled 的窗口变
  /// 横屏自动进全屏立即拉回，表现为退不出全屏。用该时间戳抑制退出后短暂窗口内的自动进全屏。
  ///
  /// 手动与自动退出一视同仁：窗口从横屏转回竖屏总有延迟，这段时间里窗口宽高比
  /// 仍是横屏，不抑制就会被立刻拉回全屏。传感器驱动的进全屏（landscape 分支）
  /// 不看这个时间戳，所以退出后立刻转回横屏依然能正常进全屏。
  static const _autoFullScreenSuppression = Duration(milliseconds: 600);
  DateTime _lastFsExitAt = DateTime.fromMillisecondsSinceEpoch(0);

  Duration get autoFullScreenSuppressionRemaining {
    final remaining =
        _autoFullScreenSuppression - DateTime.now().difference(_lastFsExitAt);
    return remaining.inMilliseconds > 0 ? remaining : Duration.zero;
  }

  bool get suppressAutoFullScreen =>
      autoFullScreenSuppressionRemaining > Duration.zero;

  bool _foregroundResyncing = false;
  bool get foregroundResyncing => _foregroundResyncing;

  Future<void> resyncForegroundState() async {
    if (!OS.isHarmony || _foregroundResyncing) return;
    _foregroundResyncing = true;
    try {
      await WidgetsBinding.instance.endOfFrame;
      await resyncSystemBars();
      await OrientationPolicy.onForeground();
      if (PlatformUtils.isMobile &&
          !OrientationPolicy.keepCurrentOrientation &&
          isFullScreen.value &&
          !isVertical &&
          !WindowFacts.isWindowMode &&
          !WindowFacts.isFreeWindowMode) {
        await _waitForLandscapeViewport();
      }
      await resyncSystemBars();
      // 等 MediaQuery 跟随最终视口更新后再放开自动退出，避免用旧方向误判。
      await WidgetsBinding.instance.endOfFrame;
    } finally {
      _foregroundResyncing = false;
    }
  }

  // 每次读取而不缓存：播放器是跨页面存活的单例，缓存会让在设置页改完
  // 「默认全屏方向」后本次会话仍用旧值，表现为「改了没反应」。
  // horizontalScreen 同理：鸿蒙上它由设备形态/内外屏自动判定，折叠切换后
  // 必须读到新值，不能缓存。
  FullScreenMode get mode => Pref.fullScreenMode;
  bool get horizontalScreen => Pref.horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    // 鸿蒙的方向不在这里决策，见 OrientationPolicy（形态 + 页面 + 全屏）。
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid || OS.isHarmony) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  // 全屏
  bool _fsProcessing = false;
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isDesktopPip) return;
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    _fsProcessing = true;
    // 任何一次真正的全屏切换都作废挂起的自动退出确认，避免刚切完又被延迟退出。
    // 由 _scheduleAutoExitFullScreen 的回调调用时定时器已置空，这里是空操作。
    _cancelAutoExitFs();
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile && !WindowFacts.isFreeWindowMode) {
          hideSystemBar();
          if (OS.isHarmony) {
            // 鸿蒙：方向由 OrientationPolicy 唯一决策——手机竖屏播放形态以及
            // 非方形横屏适配设备（平板/三折叠三屏/阔折叠/手机强制横屏适配）在
            // 竖屏进入横屏视频全屏时主动转横屏，竖屏视频与方形屏/横屏入全屏
            // 保持原方向。
            await OrientationPolicy.setFullScreen(true);
            // 横屏视频等视口真正变横屏再置全屏布局，避免全屏先在竖屏/中间
            // 尺寸渲染导致比例错误和动画跳变。不主动转屏（等价旧「不改变当前
            // 方向」）时窗口不会旋转，跳过等待。
            if (!WindowFacts.isWindowMode &&
                !isVertical &&
                !OrientationPolicy.keepCurrentOrientation) {
              await _waitForLandscapeViewport();
              // 从竖屏强制转横时保持 userLandscape，等下一次传感器变化再跟随；
              // 已经在横屏的自动全屏才收口 systemDecided，防止前摄朝下转竖屏。
              OrientationPolicy.onLandscapeSettled();
            }
          } else {
            await changeOrientation(
              isVertical: isVertical,
              orientation: orientation,
            );
          }
        } else {
          await enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        if (PlatformUtils.isMobile && !WindowFacts.isFreeWindowMode) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (OS.isHarmony) {
            // 横屏视频退出全屏只下发一次 USER_ROTATION_PORTRAIT。窗口转到竖屏后
            // 保持该策略，等下一次传感器变化再跟随；不能立即补发 systemDecided，
            // 否则设备仍横置时会重新转横，留下「横屏非全屏 + 系统状态栏」。
            _lastFsExitAt = DateTime.now();
            await OrientationPolicy.setFullScreen(false);
            // 等窗口真正变成竖屏再切非全屏布局，否则旋转过程中会先闪一帧
            // 横屏非全屏布局。
            if (!WindowFacts.isWindowMode &&
                OrientationPolicy.isTemporaryPortrait) {
              await _waitForPortraitViewport();
            }
          } else {
            if (orientation == null && mode == .none) {
              return;
            }
            _lastFsExitAt = DateTime.now();
            // 鸿蒙mate80开启旋转锁定时，原生setPreferredOrientation可能长时间
            // 不返回。加超时保证退出
            await resetScreenRotation()?.timeout(
              const Duration(milliseconds: 500),
              onTimeout: () {},
            );
          }
        } else {
          await exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  /// 同一 HDR 片源进出系统画中画，优先让 mpv 改投另一块 Surface。
  /// 音频、字幕和网络缓存都留在原播放器上，无需重新打开媒体。
  Future<bool> _switchPipOutput() async {
    final video = videoController;
    if (!OS.isHarmony || isLive || video == null || playerDisposed) {
      return false;
    }
    final elapsed = Stopwatch()..start();
    try {
      final texture = _pipTexture.value;
      if (texture != null) {
        if (_ohosOutput != _appliedOutput) return false;
        _pipTexture.value = null;
        await texture.detach(restore: true);
        // 系统已销毁主窗 Surface 时，旧 XComponent 可能不再回报新 wid。
        // 仅在这种情况下重挂 Video，保留同一媒体和 Player。
        if (!texture.hasMainSurface && _playerCount > 0) {
          _hdrViewGeneration.value++;
        }
        await texture.waitForMainView(
          shouldWait: () =>
              !isPipMode &&
              _playerCount > 0 &&
              SchedulerBinding.instance.framesEnabled,
        );
        debugPrint(
          '[PlPlayer] PiP -> HDR: reused player in ${elapsed.elapsedMilliseconds}ms',
        );
        return true;
      }
      if (!isPipMode || !usesHdrView) return false;
      _pipTexture.value = await OhosPipTexture.attach(
        video,
        onLost: () => unawaited(_playerQueue.requestRebuild()),
      );
      debugPrint(
        '[PlPlayer] HDR -> PiP: reused player in ${elapsed.elapsedMilliseconds}ms',
      );
      return true;
    } catch (error) {
      debugPrint('[PlPlayer] PiP output switch failed, rebuilding: $error');
      return false;
    }
  }

  /// 切换输出，无法复用时按当前需要重建播放器，保留进度、播放状态与倍速。
  /// 只由 [_playerQueue] 调用，失败向上抛，由它记下待重试。
  Future<void> _rebuildForRenderPath() async {
    // 上一次重建失败后，重试可能落在页面已经销毁之后
    if (_playerCount == 0) return;
    final owner = playOwner;
    _playbackIntent.begin(
      playing:
          !playerStatus.isCompleted &&
          (playerStatus.isPlaying ||
              (_videoPlayerController?.state.playing ?? false)),
    );
    late final bool reused;
    final bool resume;
    try {
      reused = await _switchPipOutput();
      if (_playerCount == 0) return;
      if (!reused) {
        // open 会先清零进度，mpv 尚未上报 time-pos 时用最近的有效进度兜底。
        final live = positionInMilliseconds;
        final pos = live > 0
            ? Duration(milliseconds: live)
            : (_lastValidPosition ?? Duration(seconds: position.value));
        await _createVideoController(dataSource, pos, _volume, isRebuild: true);
        final player = _videoPlayerController;
        if (player == null) return;
        if (!isLive && player.state.rate != _playbackSpeed.value) {
          await setPlaybackSpeed(_playbackSpeed.value);
        }
      }
      resume =
          _playbackIntent.wantsPlay &&
          owner == playOwner &&
          (_playbackIntent.deferredPlay ||
              !(_videoPlayerController?.state.playing ?? false));
    } finally {
      _playbackIntent.end();
    }
    final player = _videoPlayerController;
    if (_playerCount == 0 || player == null) return;
    if (resume) {
      await play();
    }
    // 只有新 Player 需要页面重挂字幕轨、SponsorBlock 等。
    if (!reused && _playerCount > 0) playerRebuilt.value++;
  }

  void _onRenderPathRebuildFailed(Object error, StackTrace stackTrace) {
    if (kDebugMode) {
      debugPrint(stackTrace.toString());
      debugPrint('_rebuildForRenderPath failed: $error');
    }
    // 旧播放器多半已经 dispose，画面是黑的；切换清晰度会重建播放器并重试。
    SmartDialog.showToast('切换播放画面失败，切换清晰度可重试');
  }

  /// 等待平台视口真正旋转到目标方向（按引擎上报的物理尺寸判断），带超时
  /// 兜底。旋转动画期间先保持当前布局，避免先渲染一帧方向不匹配的布局造成
  /// 闪烁。
  Future<void> _waitForViewport({
    required bool landscape,
    Duration timeout = const Duration(milliseconds: 600),
  }) async {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final view = views.first;
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsedMilliseconds < timeout.inMilliseconds) {
      final size = view.physicalSize;
      if ((size.width > size.height) == landscape) return;
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }

  /// 等待平台视口旋转为横屏（宽>高），带超时兜底。
  Future<void> _waitForLandscapeViewport({
    Duration timeout = const Duration(milliseconds: 600),
  }) => _waitForViewport(landscape: true, timeout: timeout);

  /// 等待平台视口旋转为竖屏（高≥宽），带超时兜底。
  Future<void> _waitForPortraitViewport({
    Duration timeout = const Duration(milliseconds: 600),
  }) => _waitForViewport(landscape: false, timeout: timeout);

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    dynamic aid,
    dynamic bvid,
    dynamic cid,
    dynamic epid,
    dynamic seasonId,
    dynamic pgcType,
    VideoType? videoType,
  }) {
    if (isLive ||
        !enableHeart ||
        progress == 0 ||
        (playerStatus.isPaused && !isManual)) {
      return null;
    }

    Future<void> send() {
      return VideoHttp.heartBeat(
        aid: aid ?? _aid,
        bvid: bvid ?? _bvid,
        cid: cid ?? this.cid,
        progress: progress,
        epid: epid ?? _epid,
        seasonId: seasonId ?? _seasonId,
        subType: pgcType ?? _pgcType,
        videoType: videoType ?? _videoType,
      );
    }

    switch (type) {
      case .playing:
        if (progress - _heartDuration >= 5) {
          _heartDuration = progress;
          return send();
        }
      case .status:
        if (progress - _heartDuration >= 2) {
          _heartDuration = progress;
          return send();
        }
      case .completed:
        if (playerStatus.isCompleted &&
            (durationInMilliseconds - positionInMilliseconds) <= 1000) {
          progress = -1;
        }
        return send();
    }
    return null;
  }

  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    final handler = videoPlayerServiceHandler;
    handler?.updateRepeatMode(type);
    // 视频页循环模式也支持从播控中心/实况窗切换
    handler?.onRepeatModeChanged = (repeat) async {
      setPlayRepeat(repeat);
    };
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
    });
  }

  // isCloseAll 由外部页面直接置位（新 ohos 提交的写法），故为公开字段
  bool isCloseAll = false;

  /// 播放器销毁时恢复方向。
  ///
  /// 鸿蒙上方向策略由 `OrientationPolicy` 统一决策（形态 + 页面 + 全屏）：
  /// 离开播放页由路由观察器把策略切到该页面应有的值，销毁时不再单独设方向，
  /// 避免两处写策略互相覆盖。
  Future<void>? resetScreenRotation() {
    if (OS.isHarmony) {
      return null;
    }
    if (horizontalScreen) {
      return fullMode();
    }
    return portraitUpMode();
  }

  void onCloseAll() {
    isCloseAll = true;
    if (PlatformUtils.isDesktop) {
      exitDesktopFullScreen();
    } else {
      //规避鸿蒙悬浮窗全屏下，返回主页，方向不更新
      triggerFullScreen(status: false);
    }
    // dispose 同步返回，播放器的真正销毁交给后台任务
    dispose();
    // 批量退出不走一镜到底：全屏/系统栏/安全区还在异步恢复，播放页按过渡态
    // 布局收拢会落在错误位置；这次退场本就叠着多条路由，退化成默认转场即可
    skipVideoPageTransitionOnBulkExit();
    Get.until((route) => route.isFirst);
  }

  /// 与上游一致：同步返回，不把播放器的销毁挂在调用方（返回帧）上。
  ///
  /// `Player.dispose()` 里的 `mpv_terminate_destroy` 会 join libmpv 的播放/
  /// 渲染线程（鸿蒙上实测 0.5–0.8s，见 devtools trace 的 vsyncOverhead
  /// 497ms/492ms/834ms），不能落在返回帧上；这里只做同步状态收尾，销毁交给
  /// [_destroyPlayer] 在当前帧出图后执行。
  void dispose() {
    // 每次减1，最后销毁
    resetScreenRotation();
    cancelLongPressTimer();
    if (!isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    _playerCount = 0;
    if (removeSafeArea) {
      showSystemBar();
    }
    danmakuController = null;
    _stopOrientationListener();
    _disableAutoEnterPip();
    setPlayCallBack(null);
    dmState.clear();
    if (showSeekPreview) {
      _clearPreview();
    }
    if (Platform.isAndroid) {
      AndroidHelper$ToDart.onUserLeaveHint = null;
    } else if (Platform.isIOS) {
      IOSPipHelper.dispose();
    }
    _timer?.cancel();
    // _position.close();
    // _playerEventSubs?.cancel();
    // _sliderPosition.close();
    // _sliderTempPosition.close();
    // _isSliderMoving.close();
    // _duration.close();
    // _buffered.close();
    // _showControls.close();
    // _controlsLock.close();

    // playerStatus.close();
    // dataStatus.close();

    if (PlatformUtils.isDesktop && isAlwaysOnTop.value) {
      WindowController.instance.window?.isAlwaysOnTop = false;
    }

    _removeListeners();
    // 播控回调属于页面，替换 Player 的空档也要接收用户按下的暂停。
    if (Floating().onPipAction == _onPipAction) {
      Floating().onPipAction = null;
    }
    if (Floating().onPipModeChanged == _onPipModeChanged) {
      Floating().onPipModeChanged = null;
    }
    _positionListeners.clear();
    _statusListeners.clear();
    _stopWakeLockTimer();
    WakelockPlus.disable();
    if (kDebugMode) {
      debugPrint('dispose player');
    }

    final player = _videoPlayerController;
    final pending = _playerQueue.tail;
    _videoPlayerController = null;
    _videoControllerNotifier.value = null;
    _instance = null;
    videoPlayerServiceHandler?.clear();
    HarmonyChannel.releaseContinuation(this);

    if (player != null) {
      unawaited(_destroyPlayer(player, pending));
    }
  }

  /// 销毁底层 Player（在后台执行，不阻塞调用方）。
  ///
  /// - 先等当前帧（返回帧）完整出图，避免把收尾工作挤进转场；
  ///   后台/无帧可分时最多等 1s，绝不会永远不销毁。
  /// - 正在创建数据源/VideoController 或重建渲染路径时先等它收尾（带超时）。
  /// - 失败只记日志：销毁路径不向外抛，避免拖累退出流程。
  Future<void> _destroyPlayer(
    Player player,
    Future<void>? pending,
  ) async {
    try {
      // 返回帧出图后再动手；无帧可等时退化为超时，保证一定执行。
      await SchedulerBinding.instance.endOfFrame.timeout(
        const Duration(seconds: 1),
        onTimeout: () {},
      );
      if (pending != null) {
        try {
          await pending.timeout(const Duration(seconds: 3));
        } on TimeoutException {
          debugPrint(
            '[PlPlayer] dispose: pending task still running after 3s, forcing teardown',
          );
        }
      }
      await _disposePlayerSafely(player);
    } catch (err, stackTrace) {
      debugPrint('[PlPlayer] dispose failed: $err\n$stackTrace');
    }
  }

  /// 销毁底层 Player（调用方需要等它完成时使用，例如切换渲染路径）。
  Future<void> _disposePlayerSafely(Player? player) async {
    if (player == null) return;
    final texture = _pipTexture.value;
    if (texture != null && identical(texture.player, player)) {
      _pipTexture.value = null;
      try {
        await texture.detach(restore: false);
      } catch (error) {
        debugPrint('[PlPlayer] PiP texture cleanup failed: $error');
      }
    }
    await player.dispose();
  }

  static void updatePlayCount() {
    if (_instance?._playerCount == 1) {
      _instance?.dispose();
    } else {
      _instance?._playerCount -= 1;
    }
  }

  void setContinuePlayInBackground() {
    continuePlayInBackground.value = !continuePlayInBackground.value;
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
  }

  void setOnlyPlayAudio() {
    onlyPlayAudio.value = !onlyPlayAudio.value;
    videoPlayerController?.setVideoTrack(
      onlyPlayAudio.value ? VideoTrack.no() : VideoTrack.auto(),
    );
  }

  /// 进度条预览缩略图缓存，每个 value 都是一张 GPU 纹理。
  ///
  /// Flutter 的 `ImageCache`（含内存压力回调）不会管这个自建 map，所以必须自己
  /// 设上限，否则拖拽进度条会把整段视频的缩略图一直留住。按数量做 LRU 淘汰
  /// （缩略图尺寸小而均匀），淘汰时显式 dispose。
  static const int _kPreviewCacheLimit = 40;

  late final Map<String, ui.Image?> previewCache = {};
  final List<String> _previewCacheOrder = [];

  /// 写入缩略图并维持 LRU 上限。由 VideoShotImage 取图成功后调用。
  void cachePreviewImage(String key, ui.Image image) {
    final old = previewCache[key];
    if (old != null && !identical(old, image)) old.dispose();
    previewCache[key] = image;

    _previewCacheOrder
      ..remove(key)
      ..add(key);

    while (_previewCacheOrder.length > _kPreviewCacheLimit) {
      final evicted = _previewCacheOrder.removeAt(0);
      previewCache.remove(evicted)?.dispose();
    }

    // 加载中的占位项（value 为 null）不进 LRU 队列，顺带清理，避免 key 无界增长。
    if (previewCache.length > _kPreviewCacheLimit * 2) {
      final tracked = _previewCacheOrder.toSet();
      previewCache.removeWhere((k, v) => v == null && !tracked.contains(k));
    }
  }

  /// 命中时刷新 LRU 顺序。
  void touchPreviewImage(String key) {
    if (_previewCacheOrder.remove(key)) _previewCacheOrder.add(key);
  }

  LoadingState<VideoShotData>? videoShot;
  // 悬浮进度条预览的横坐标（-1/未悬浮时为 null）
  double? hoverDx;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;
  late final previewIndex = RxnInt();

  void updatePreviewIndex(int seconds) {
    if (videoShot == null) {
      videoShot = LoadingState.loading();
      getVideoShot();
      return;
    }
    if (videoShot case Success(:final response)) {
      showPreview.value = true;
      final index = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
      if (previewIndex.value != index) {
        previewIndex.value = index;
      } else if (hoverDx != null) {
        previewIndex.refresh();
      }
    }
  }

  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      hidePreview();
    }
  }

  void hidePreview() {
    hoverDx = null;
    showPreview.value = false;
  }

  void _clearPreview() {
    hidePreview();
    previewIndex.value = null;
    videoShot = null;
    final seen = <ui.Image>{};
    for (final i in previewCache.values) {
      // 同一张图可能被多个 key 引用，重复 dispose 会触发
      // "Cannot dispose image twice"，按对象身份去重。
      if (i != null && seen.add(i)) i.dispose();
    }
    previewCache.clear();
    _previewCacheOrder.clear();
  }

  Future<void> getVideoShot() async {
    videoShot = await VideoHttp.videoshot(bvid: bvid, cid: cid!);
  }

  int _screenshotState = 0;
  Future<void> takeScreenshot() async {
    if (_screenshotState > 0) return;
    _screenshotState = 1;
    try {
      SmartDialog.showToast('截图中');
      // 鸿蒙 media_kit fork 的 screenshot 返回 Uint8List（上游 fork 返回 ui.Image）
      final bytes = await videoPlayerController?.screenshot(
        format: 'image/png',
      );
      if (bytes == null) {
        SmartDialog.showToast('截图失败');
        return;
      }
      final time = DurationUtils.formatDuration(
        positionInMilliseconds / 1000,
      ).replaceAll(':', '-');
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      await showDialog(
        context: Get.context!,
        requestFocus: true,
        builder: (context) {
          void save() {
            if (_screenshotState > 1) return;
            _screenshotState = 2;
            Get.back();
            ImageUtils.saveByteImg(
              bytes: bytes,
              fileName: 'screenshot_${cid}_$time',
            );
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                final key = event.logicalKey;
                if (key == .keyS || key == .enter || key == .numpadEnter) {
                  save();
                  return .handled;
                }
              }
              return .ignored;
            },
            child: GestureDetector(
              onTap: save,
              child: ScreenshotLayout(
                color: ColorScheme.of(context).onInverseSurface,
                child: Image.memory(bytes),
              ),
            ),
          );
        },
      );
    } catch (e, s) {
      debugPrint('[takeScreenshot] failed: $e\n$s');
      SmartDialog.showToast('截图失败');
    } finally {
      // 中途任何异常都必须复位，否则此后所有截图都会被开头的守卫静默丢弃。
      _screenshotState = 0;
    }
  }

  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      if (playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      if ((Platform.isAndroid || OS.isHarmony) && _playerCount <= 1) {
        _disableAutoEnterPip();
        if (!setSystemBrightness) {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      }

      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isDesktopPip) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}
