import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/image_viewer/hero_dialog_route.dart';
import 'package:PiliPlus/common/widgets/keep_alive_wrapper.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_behavior.dart'
    show NoOverscrollIndicator;
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show tabBarView, platformAlwaysClampingPhysics, platformClampingPhysics;
import 'package:PiliPlus/common/widgets/simple_app_bar.dart';
import 'package:PiliPlus/common/widgets/svg/play_icon.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_transition.dart';
import 'package:PiliPlus/harmony_adapt/orientation/orientation_policy.dart';
import 'package:PiliPlus/harmony_adapt/window/window_facts.dart';
import 'package:PiliPlus/models/common/episode_panel_type.dart';
import 'package:PiliPlus/models/common/pgc_episode_type.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/section.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/choice.dart';
import 'package:PiliPlus/models_new/video/video_tag/data.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/danmaku/view.dart';
import 'package:PiliPlus/pages/episode_panel/view.dart';
import 'package:PiliPlus/pages/video/ai_conclusion/view.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/view.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/view.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/widgets/intro_detail.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/widgets/season.dart'
    as pgc;
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/view.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/page.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/season.dart'
    as ugc;
import 'package:PiliPlus/pages/video/member/controller.dart';
import 'package:PiliPlus/pages/video/member/view.dart';
import 'package:PiliPlus/pages/video/related/view.dart';
import 'package:PiliPlus/pages/video/reply/controller.dart';
import 'package:PiliPlus/pages/video/reply/view.dart';
import 'package:PiliPlus/pages/video/view_point/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/pages/video/widgets/intro_layout.dart';
import 'package:PiliPlus/pages/video/widgets/player_focus.dart';
import 'package:PiliPlus/pages/video/widgets/player_menu_layout.dart';
import 'package:PiliPlus/pages/video/widgets/player_overlay_layout.dart';
import 'package:PiliPlus/pages/video/widgets/video_cover_layout.dart';
import 'package:PiliPlus/pages/video/widgets/video_header.dart';
import 'package:PiliPlus/pages/video/widgets/video_layout.dart';
import 'package:PiliPlus/pages/video/widgets/video_layout_builder.dart';
import 'package:PiliPlus/pages/video/widgets/video_layout_constraints.dart';
import 'package:PiliPlus/pages/video/widgets/video_layout_v.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart'
    show shutdownTimerService;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/extension/context_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/max_screen_size.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart';
import 'package:floating/floating.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:os_type/os_type.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

const _kIconShaows = [Shadow(blurRadius: 1.5, color: Colors.black)];

class VideoDetailPageV extends StatefulWidget {
  const VideoDetailPageV({super.key});

  @override
  State<VideoDetailPageV> createState() => _VideoDetailPageVState();
}

class _VideoDetailPageVState extends State<VideoDetailPageV>
    with RouteAware, RouteAwareMixin, WidgetsBindingObserver {
  final heroTag = Get.arguments['heroTag'];

  late final VideoDetailController videoDetailController;
  late final VideoReplyController _videoReplyController;
  PlPlayerController? plPlayerController;

  // intro ctr
  late final CommonIntroController introController;
  late final UgcIntroController ugcIntroController;
  late final PgcIntroController pgcIntroController;
  late final LocalIntroController localIntroController;

  // dart format off
  CommonIntroController _initIntroCtr() {
    if (videoDetailController.isFileSource) {
      return localIntroController = Get.put(LocalIntroController(), tag: heroTag);
    } else if (videoDetailController.isUgc) {
      return ugcIntroController = Get.put(UgcIntroController(), tag: heroTag);
    } else {
      return pgcIntroController = Get.put(PgcIntroController(), tag: heroTag);
    }
  }
  // dart format on

  bool get autoExitFullscreen =>
      videoDetailController.plPlayerController.autoExitFullscreen;

  bool get autoPlayEnable =>
      videoDetailController.plPlayerController.autoPlayEnable;

  bool get enableVerticalExpand =>
      videoDetailController.plPlayerController.enableVerticalExpand;

  bool get pipNoDanmaku =>
      videoDetailController.plPlayerController.pipNoDanmaku;

  bool isShowing = true;

  bool get isFullScreen =>
      videoDetailController.plPlayerController.isFullScreen.value;

  /// 真实窗口方向（高 >= 宽）。上游 `isPortrait` 表示 `layoutType == .V`，
  /// 手机横屏时 `layoutType` 仍为 `.V`、平板竖屏时为 `.HS/.SV`，方向判定
  /// 必须基于 `_windowIsPortrait` 而非 `isPortrait`。
  bool _windowIsPortrait = true;

  /// 判断，窗口由横屏全屏旋转回竖屏：应自动退出全屏
  /// 竖屏视频全屏时窗口自始至终为竖屏：不应退出或渲染成普通布局
  bool _windowWasLandscapeInFullScreen = false;
  Timer? _autoEnterFullScreenTimer;

  /// 横版视频在“竖屏窗口 + 全屏”是旋转退出全屏时的瞬态
  /// （窗口已转回竖屏、全屏状态尚未退出）。此时按普通页面布局渲染，
  /// 避免“竖屏全屏居中”一闪后跳到页面顶部播放位。
  bool get _layoutFullScreen {
    if (!isFullScreen) return false;
    final constrainedWindow =
        (OS.isHarmony && WindowFacts.isWindowMode) || isWindowMode;
    final invalidPortraitFullScreen =
        _windowIsPortrait &&
        _windowWasLandscapeInFullScreen &&
        !constrainedWindow &&
        !videoDetailController.isVertical.value &&
        videoDetailController.plPlayerController.mode != FullScreenMode.none &&
        videoDetailController.plPlayerController.mode !=
            FullScreenMode.vertical &&
        videoDetailController.plPlayerController.mode != FullScreenMode.gravity;
    return !invalidPortraitFullScreen;
  }

  bool get _shouldShowSeasonPanel {
    if (videoDetailController.isFileSource ||
        isPortrait ||
        !videoDetailController.plPlayerController.horizontalSeasonPanel) {
      return false;
    }
    if (videoDetailController.isUgc) {
      final videoDetail = ugcIntroController.videoDetail.value;
      return videoDetail.hasParts ||
          _hasRenderableSeason(videoDetail.ugcSeason?.sections);
    }
    return pgcIntroController.pgcItem.hasEpisodesOrSeasons;
  }

  /// 合集数据是否足以渲染播放列表面板，避免空 sections 在宽屏侧栏崩溃。
  static bool _hasRenderableSeason(List<SectionItem>? sections) =>
      sections?.any((section) => section.episodes?.isNotEmpty == true) ?? false;

  final videoReplyPanelKey = GlobalKey(debugLabel: 'videoReplyPanelKey');
  final videoRelatedKey = GlobalKey(debugLabel: 'videoRelatedKey');
  final videoIntroKey = GlobalKey(debugLabel: 'videoIntroKey');

  Worker? _pipModeWorker;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  /// 顶部间距固定值：首次捕获的状态栏高度，避免退出全屏时状态栏显现导致画面跳动。
  double? _fixedTopInset;

  EdgeInsets get _effectivePadding => videoDetailController.removeSafeArea
      ? .zero
      : _windowIsPortrait && _fixedTopInset != null
      ? padding.copyWith(top: _fixedTopInset)
      : padding;

  @override
  void initState() {
    super.initState();

    videoDetailController = Get.put(VideoDetailController(), tag: heroTag);

    introController = _initIntroCtr();

    _setPlayCallBack();

    if (videoDetailController.removeSafeArea) {
      hideSystemBar();
    }

    // 画中画状态翻转时强制重建，防止 PiP 结束时无视口变化导致页面滞留在画中画布局。
    _pipModeWorker = ever(
      videoDetailController.plPlayerController.pipModeRx,
      (_) {
        if (mounted) setState(() {});
      },
    );

    if (videoDetailController.showReply) {
      _videoReplyController = Get.put(
        VideoReplyController(heroTag: heroTag),
        tag: heroTag,
      );
    }

    videoSourceInit();

    WidgetsBinding.instance.addObserver(this);
    WindowFacts.foldTransition.addListener(_onFoldTransitionChange);
  }

  // 获取视频资源，初始化播放器
  void videoSourceInit() {
    videoDetailController.queryVideoUrl(autoFullScreenFlag: true);
    if (videoDetailController.autoPlay) {
      plPlayerController = videoDetailController.plPlayerController;
      plPlayerController!
        ..addStatusLister(playerListener)
        ..addPositionListener(positionListener);
    }
  }

  void positionListener(Duration position) {
    videoDetailController.playedTime = position;
  }

  void _onFoldTransitionChange() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    final isResume = state == .resumed;
    final ctr = videoDetailController.plPlayerController..visible = isResume;
    if (isResume) {
      unawaited(
        ctr.resyncForegroundState().then((_) {
          if (mounted) setState(() {});
        }),
      );
      if (!ctr.showDanmaku) {
        introController.startTimer();
        ctr.showDanmaku = true;
      }
    } else if (state == .paused) {
      introController.cancelTimer();
      ctr.showDanmaku = false;
    }
  }

  @override
  void handleStatusBarTap() {
    if (!Pref.enableStatusBarTapToTop) return;
    if (!isShowing) return;
    if (_lifecycleState != AppLifecycleState.resumed) return;
    if (videoDetailController.nestedScrollController.hasClients) {
      videoDetailController.animToTop();
      return;
    }
    final hasIntroTab =
        !(videoDetailController.isVertical.value && !_windowIsPortrait);
    final tabIndex = videoDetailController.tabCtr.index;
    final replyIndex = hasIntroTab ? 1 : 0;
    final seasonIndex = replyIndex + (videoDetailController.showReply ? 1 : 0);
    if (hasIntroTab && tabIndex == 0) {
      videoDetailController.introScrollCtr?.animToTop();
    } else if (tabIndex == replyIndex && videoDetailController.showReply) {
      _videoReplyController.animateToTop();
    } else if (tabIndex == seasonIndex && _shouldShowSeasonPanel) {}
  }

  void _setPlayCallBack() {
    PlPlayerController.setPlayCallBack(
      playCallBack,
      playOwner: (tag: heroTag, type: introController.runtimeType),
    );
  }

  Future<void>? playCallBack() {
    if (!isShowing) {
      plPlayerController
        ?..addStatusLister(playerListener)
        ..addPositionListener(positionListener);
    }
    return plPlayerController?.play();
  }

  // 播放器状态监听
  Future<void> playerListener(PlayerStatus status) async {
    _overlayContext?.refresh();

    final positions = videoDetailController.nestedScrollController.positions;
    if (positions.isNotEmpty) {
      final position = positions.single as NestedScrollPosition;
      if (status.isPlaying) {
        final offset = videoDetailController.videoHeight - position.pixels;
        if (offset.toPrecision(2) <
            videoDetailController.minVideoHeight.toPrecision(2)) {
          position.localJumpTo(0.0);
        }
      }
      position.applyContentDimensions(
        position.minScrollExtent,
        position.maxScrollExtent + videoDetailController.lastPinnedHeight,
      );
    }

    if (status.isCompleted) {
      try {
        if (videoDetailController
                .steinEdgeInfo
                ?.edges
                ?.questions
                ?.firstOrNull
                ?.choices
                ?.isNotEmpty ==
            true) {
          videoDetailController.showSteinEdgeInfo.value = true;
          return;
        }
      } catch (_) {}

      bool exitFlag = true;

      /// 顺序播放 列表循环
      if (shutdownTimerService.isWaiting) {
        shutdownTimerService.handleWaiting();
      } else {
        switch (plPlayerController!.playRepeat) {
          case PlayRepeat.singleCycle:
            exitFlag = false;
            plPlayerController!.play(repeat: true);
          case PlayRepeat.listOrder:
          case PlayRepeat.listCycle:
          case PlayRepeat.autoPlayRelated:
            exitFlag = !introController.nextPlay();
          case PlayRepeat.pause:
        }
      }

      if (exitFlag) {
        if (autoExitFullscreen) {
          plPlayerController!.triggerFullScreen(status: false);
          if (plPlayerController!.controlsLock.value) {
            plPlayerController!.onLockControl(false);
          }
        } else {
          // 鸿蒙/安卓走 floating 插件查询画中画状态（上游用的是 JNI AndroidHelper）
          if (plPlayerController!.controlsLock.value &&
              ((!Platform.isAndroid && !OS.isHarmony) ||
                  await Floating().pipStatus == PiPStatus.disabled)) {
            plPlayerController!.onLockControl(false);
          }
        }
      }
    }
  }

  // 继续播放或重新播放
  void continuePlay() {
    plPlayerController!.play();
  }

  /// 未开启自动播放时触发播放
  Future<void>? handlePlay() {
    if (!videoDetailController.isFileSource) {
      if (videoDetailController.isQuerying) {
        if (kDebugMode) debugPrint('handlePlay: querying');
        return null;
      }
      if (videoDetailController.videoUrl == null ||
          videoDetailController.audioUrl == null) {
        if (kDebugMode) {
          debugPrint('handlePlay: videoUrl/audioUrl not initialized');
        }
        videoDetailController.queryVideoUrl();
        return null;
      }
    }
    final plPlayerController = this.plPlayerController =
        videoDetailController.plPlayerController;
    videoDetailController.autoPlay = true;
    plPlayerController
      ..addStatusLister(playerListener)
      ..addPositionListener(positionListener);
    if (plPlayerController.preInitPlayer) {
      if (plPlayerController.autoEnterFullScreen) {
        plPlayerController.triggerFullScreen();
      }
      return plPlayerController.play();
    } else {
      return videoDetailController.playerInit(
        autoplay: true,
        autoFullScreenFlag: true,
      );
    }
  }

  @override
  void dispose() {
    _autoEnterFullScreenTimer?.cancel();
    WindowFacts.foldTransition.removeListener(_onFoldTransitionChange);
    _pipModeWorker?.dispose();
    _clearOverlay();

    plPlayerController
      ?..removeStatusLister(playerListener)
      ..removePositionListener(positionListener);

    Get.delete<HorizontalMemberPageController>(
      tag: videoDetailController.heroTag,
    );

    if (!Get.previousRoute.startsWith('/video')) {
      if ((Platform.isAndroid || OS.isHarmony) &&
          !videoDetailController.setSystemBrightness) {
        ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
      }
      PlPlayerController.setPlayCallBack(null);
    }

    if (!videoDetailController.isFileSource) {
      if (videoDetailController.isUgc) {
        ugcIntroController
          ..cancelTimer()
          ..videoDetail.close();
      } else {
        pgcIntroController.cancelTimer();
      }
    }

    if (!videoDetailController.removeSafeArea) {
      showSystemBar();
    }

    if (!videoDetailController.plPlayerController.isCloseAll) {
      videoPlayerServiceHandler?.onVideoDetailDispose(heroTag);
      if (plPlayerController != null) {
        videoDetailController.makeHeartBeat();
        plPlayerController!.dispose();
      } else {
        PlPlayerController.updatePlayCount();
      }
    }
    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  @override
  void didPop() {
    super.didPop();
    _leaveVideoPage();
  }

  void _leaveVideoPage() {
    isShowing = false;
    _autoEnterFullScreenTimer?.cancel();
  }

  @override
  // 离开当前页面时
  void didPushNext() {
    if (Get.routing.route is HeroDialogRoute) {
      videoDetailController.imageview = true;
      return;
    }
    super.didPushNext();
    _leaveVideoPage();

    WidgetsBinding.instance.removeObserver(this);

    if ((Platform.isAndroid || OS.isHarmony) &&
        !videoDetailController.setSystemBrightness) {
      ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
    }

    introController.cancelTimer();

    videoDetailController
      ..videoState.value = false
      ..cancelBlockListener()
      ..playerStatus = plPlayerController?.playerStatus
      ..brightness = plPlayerController?.brightness.value;
    if (plPlayerController != null) {
      videoDetailController.makeHeartBeat();
      plPlayerController!
        ..removeStatusLister(playerListener)
        ..removePositionListener(positionListener)
        ..pause();
    }
  }

  @override
  // 返回当前页面时
  void didPopNext() {
    super.didPopNext();

    if (videoDetailController.imageview) {
      videoDetailController.imageview = false;
      return;
    }

    if (videoDetailController.plPlayerController.isCloseAll) {
      return;
    }

    if (OS.isHarmony) {
      // 播放器跨页面复用，返回时先恢复本页视频方向，避免沿用下一页状态。
      videoDetailController.plPlayerController.isVertical =
          videoDetailController.isVertical.value;
    }

    // 从覆盖页面返回播放页时重新进入沉浸模式
    if (videoDetailController.removeSafeArea || isFullScreen) {
      hideSystemBar();
    }

    isShowing = true;
    if (OS.isHarmony) {
      // 布局参数未变时 VideoLayoutBuilder 会跳过重建，返回后仍需同步全屏。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !isShowing ||
            videoDetailController.plPlayerController.isPipMode) {
          return;
        }
        final layoutType = _layoutType;
        if (layoutType == null) return;
        _syncHarmonyAutoFullScreen(layoutType);
        // 同步过程中排入的帧尾回调需要下一帧执行。
        WidgetsBinding.instance.ensureVisualUpdate();
      });
    }

    WidgetsBinding.instance.addObserver(this);

    plPlayerController?.isLive = false;
    if (videoDetailController.plPlayerController.playerStatus.isPlaying &&
        videoDetailController.playerStatus != PlayerStatus.playing) {
      videoDetailController.plPlayerController.pause();
    }

    _setPlayCallBack();

    introController.startTimer();

    if (mounted &&
        (Platform.isAndroid || OS.isHarmony) &&
        !videoDetailController.setSystemBrightness) {
      if (videoDetailController.brightness != null) {
        plPlayerController?.brightness.value =
            videoDetailController.brightness!;
        if (videoDetailController.brightness != -1.0) {
          ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(
            videoDetailController.brightness!,
          );
        } else {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      } else {
        ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
      }
    }

    plPlayerController
      ?..addStatusLister(playerListener)
      ..addPositionListener(positionListener);
    if (videoDetailController.autoPlay) {
      videoDetailController.playerInit(
        autoplay: videoDetailController.playerStatus?.isPlaying ?? false,
      );
    } else if (videoDetailController.plPlayerController.preInitPlayer &&
        !videoDetailController.isQuerying &&
        videoDetailController.videoUrl != null) {
      videoDetailController.playerInit();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (videoDetailController.removeSafeArea) {
      padding = .zero;
    } else {
      padding = MediaQuery.viewPaddingOf(context);
    }
    if (padding.top > 0) {
      _fixedTopInset ??= padding.top;
    }

    final size = MediaQuery.sizeOf(context);
    _windowIsPortrait = size.height >= size.width;
    isWindowMode =
        MaxScreenSize.isWindowMode(
          width: size.width * videoDetailController.uiScale,
          height: size.height * videoDetailController.uiScale,
        ) ||
        (OS.isHarmony && WindowFacts.isWindowMode);
    videoDetailController.plPlayerController.screenRatio =
        size.height / size.width;

    if (isFullScreen) {
      if (!_windowIsPortrait) {
        _windowWasLandscapeInFullScreen = true;
      }
    } else {
      _windowWasLandscapeInFullScreen = false;
    }

    theme = videoDetailController.plPlayerController.darkVideoPage
        ? ThemeUtils.darkTheme
        : Theme.of(context);
  }

  bool removeAppBar(bool isFullScreen) =>
      PlatformUtils.isDesktop ||
      videoDetailController.removeSafeArea ||
      (OS.isHarmony && isFullScreen) ||
      (isWindowMode && isFullScreen && !_windowIsPortrait);

  void _scheduleAutoFullScreen() {
    if (_autoEnterFullScreenTimer?.isActive == true) return;
    final player = videoDetailController.plPlayerController;
    void enterFullScreen() {
      if (!mounted ||
          !isShowing ||
          _lifecycleState != AppLifecycleState.resumed ||
          player.foregroundResyncing ||
          WindowFacts.foldTransition.value ||
          _windowIsPortrait ||
          isFullScreen) {
        return;
      }
      player.triggerFullScreen(status: true, isManualFS: false);
    }

    final remaining = player.autoFullScreenSuppressionRemaining;
    if (remaining == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => enterFullScreen());
    } else {
      _autoEnterFullScreenTimer = Timer(remaining, enterFullScreen);
    }
  }

  void _scheduleAutoExitFullScreen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !isShowing || !_windowIsPortrait || !isFullScreen) {
        return;
      }
      videoDetailController.plPlayerController.triggerFullScreen(
        status: false,
        isManualFS: false,
      );
    });
  }

  /// 多个播放页共用播放器，只有当前页可以根据窗口方向切换全屏。
  void _syncHarmonyAutoFullScreen(VideoLayoutType layoutType) {
    if (!isShowing) return;
    if (isFullScreen) {
      if (!_windowIsPortrait) {
        _windowWasLandscapeInFullScreen = true;
      }
    } else {
      _windowWasLandscapeInFullScreen = false;
    }

    if (layoutType == .V) {
      if (PlatformUtils.isMobile && mounted && !isFullScreen) {
        if (videoDetailController.removeSafeArea) {
          hideSystemBar();
        }
      }
      if (PlatformUtils.isMobile) {
        final player = videoDetailController.plPlayerController;
        final aspectIsOrientation =
            !OS.isHarmony ||
            (!WindowFacts.isMiniWindow &&
                !WindowFacts.isWindowMode &&
                !WindowFacts.foldTransition.value);
        if (!_windowIsPortrait && !isFullScreen && aspectIsOrientation) {
          _scheduleAutoFullScreen();
        } else {
          _autoEnterFullScreenTimer?.cancel();
        }
        if (aspectIsOrientation &&
            _windowIsPortrait &&
            isFullScreen &&
            _windowWasLandscapeInFullScreen &&
            (!player.isManualFS || OS.isHarmony) &&
            !player.controlsLock.value &&
            !player.foregroundResyncing &&
            !videoDetailController.isVertical.value) {
          _scheduleAutoExitFullScreen();
        }
      }
    } else if (layoutType == .HS || layoutType == .SV) {
      // 4:3 等竖屏走近方形布局的非方形平板，在锁关下从竖屏临时转横进入全屏后，
      // 设备转回竖屏时同步退出全屏，与竖屏布局保持一致。
      _autoEnterFullScreenTimer?.cancel();
      if (PlatformUtils.isMobile &&
          OS.isHarmony &&
          OrientationPolicy.isTempLandscapeFullScreen &&
          !WindowFacts.isMiniWindow &&
          !WindowFacts.isWindowMode &&
          !WindowFacts.foldTransition.value &&
          _windowIsPortrait &&
          isFullScreen &&
          _windowWasLandscapeInFullScreen &&
          !videoDetailController.isVertical.value) {
        final player = videoDetailController.plPlayerController;
        if (!player.controlsLock.value && !player.foregroundResyncing) {
          _scheduleAutoExitFullScreen();
        }
      }
    } else {
      _autoEnterFullScreenTimer?.cancel();
    }
  }

  Widget _buildAppBar() {
    final scrollRatio = videoDetailController.scrollRatio.value;
    final brightness = colorScheme.brightness;
    final Brightness statusBarBrightness;
    final Brightness statusBarIconBrightness;
    final backgroundColor = isPortrait && scrollRatio > 0
        ? Color.lerp(Colors.black, colorScheme.surface, scrollRatio)!
        : Colors.black;
    if (isPortrait && scrollRatio >= 0.5) {
      statusBarBrightness = brightness;
      statusBarIconBrightness = brightness.reverse;
    } else {
      statusBarBrightness = .dark;
      statusBarIconBrightness = .light;
    }
    return SimpleAppBar(
      height: _effectivePadding.top,
      backgroundColor: backgroundColor,
      brightness: brightness,
      statusBarBrightness: statusBarBrightness,
      statusBarIconBrightness: statusBarIconBrightness,
    );
  }

  double _pinnedHeaderSliverHeightBuilder(double viewportDimension) {
    if (!isShowing) return videoDetailController.lastPinnedHeight;
    final isFullScreen = _layoutFullScreen;
    return videoDetailController.lastPinnedHeight =
        isFullScreen || !_windowIsPortrait
        ? viewportDimension
        : (plPlayerController?.playerStatus.isPlaying ?? false)
        ? videoDetailController.minVideoHeight
        : kToolbarHeight;
  }

  List<Widget> _headerSliverBuilder(bool isPipMode, bool isFullScreen) {
    return [
      VideoHeader(
        padding: _effectivePadding,
        ratio: videoDetailController.ratio,
        isVertical:
            videoDetailController.isVertical.value ||
            videoDetailController.verticalLayout,
        isFullScreen: isFullScreen || !_windowIsPortrait || isPipMode,
        callback: videoDetailController.onSetVideoConstraints,
        controller: videoDetailController.nestedScrollController,
        child: videoPlayer(),
      ),
    ];
  }

  Widget _layoutV(bool isPipMode) {
    _syncHarmonyAutoFullScreen(.V);
    final isFullScreen = _layoutFullScreen;
    final shouldShowSeasonPanel = _shouldShowSeasonPanel;
    return VideoVLayout(
      padding: _effectivePadding,
      isFullScreen: isFullScreen,
      appBar: removeAppBar(isFullScreen) ? null : Obx(_buildAppBar),
      body: ExtendedNestedScrollView(
        onlyOneScrollInBody: true,
        physics: platformClampingPhysics,
        key: videoDetailController.nestedKey,
        controller: videoDetailController.nestedScrollController,
        scrollBehavior: const NoOverscrollIndicator(),
        pinnedHeaderSliverHeightBuilder: _pinnedHeaderSliverHeightBuilder,
        headerSliverBuilder: (_, _) =>
            _headerSliverBuilder(isPipMode, isFullScreen),
        body: MiniScaffold(
          key: videoDetailController.childKey,
          body: Column(
            children: [
              buildTabBar(
                onTap: videoDetailController.animToTop,
                shouldShowSeasonPanel: shouldShowSeasonPanel,
              ),
              Expanded(
                child: tabBarView(
                  hitTestBehavior: .translucent,
                  controller: videoDetailController.tabCtr,
                  children: [
                    videoIntro(needCtr: false, expandable: true),
                    if (videoDetailController.showReply)
                      videoReplyPanel(isNested: true),
                    if (shouldShowSeasonPanel) seasonPanel,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  BuildContext? _overlayContext;
  void _clearOverlay() {
    _overlayContext = null;
  }

  Widget _buildOverlayToolBar(BuildContext context) {
    _overlayContext = context;
    final IconData icon;
    final String playStat;
    if (videoDetailController.playedTime == null) {
      icon = Icons.play_arrow_rounded;
      playStat = '立即';
    } else if (plPlayerController!.isCompleted) {
      icon = CustomIcons.replay_rounded;
      playStat = '重新';
    } else {
      icon = Icons.play_arrow_rounded;
      playStat = '继续';
    }
    final playBtn = Row(
      spacing: 2,
      mainAxisSize: .min,
      children: [
        Icon(icon, color: colorScheme.primary),
        Text(
          '$playStat播放',
          style: TextStyle(color: colorScheme.primary),
        ),
      ],
    );
    return PlayerOverlayLayout(
      onPlay: _overlayPlay,
      color: colorScheme.surface,
      onScrollRatioChanged: videoDetailController.scrollRatio.call,
      leading: Row(
        mainAxisSize: .min,
        children: [
          SizedBox(
            width: 42,
            height: 34,
            child: IconButton(
              tooltip: '返回',
              icon: Icon(
                FontAwesomeIcons.arrowLeft,
                size: 15,
                color: colorScheme.onSurface,
              ),
              onPressed: Get.back,
            ),
          ),
          SizedBox(
            width: 42,
            height: 34,
            child: IconButton(
              tooltip: '返回主页',
              icon: Icon(
                FontAwesomeIcons.house,
                size: 15,
                color: colorScheme.onSurface,
              ),
              onPressed: videoDetailController.plPlayerController.onCloseAll,
            ),
          ),
        ],
      ),
      content: playBtn,
      action: videoDetailController.playedTime == null
          ? _moreBtn(colorScheme.onSurface)
          : SizedBox(
              width: 42,
              height: 34,
              child: IconButton(
                tooltip: "更多设置",
                style: const ButtonStyle(
                  padding: WidgetStatePropertyAll(.zero),
                ),
                onPressed: () =>
                    videoDetailController.onShowSettingSheet?.call(),
                icon: Icon(
                  Icons.more_vert_outlined,
                  size: 19,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
    );
  }

  void _overlayPlay() {
    if (!videoDetailController.isFileSource) {
      if (videoDetailController.isQuerying) {
        if (kDebugMode) {
          debugPrint('handlePlay: querying');
        }
        return;
      }
      if (videoDetailController.videoUrl == null ||
          videoDetailController.audioUrl == null) {
        if (kDebugMode) {
          debugPrint('handlePlay: videoUrl/audioUrl not initialized');
        }
        videoDetailController.queryVideoUrl();
        return;
      }
    }
    if (plPlayerController == null ||
        videoDetailController.playedTime == null) {
      handlePlay();
    } else {
      plPlayerController!.onDoubleTapCenter();
    }
  }

  Widget manualPlayerWidget(double height) => Obx(() {
    if (!videoDetailController.autoPlay) {
      return Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: kToolbarHeight,
            child: Row(
              children: [
                SizedBox(
                  width: 42,
                  height: 34,
                  child: IconButton(
                    tooltip: '返回',
                    icon: const Icon(
                      FontAwesomeIcons.arrowLeft,
                      size: 15,
                      color: Colors.white,
                      shadows: [
                        Shadow(
                          blurRadius: 1.5,
                          color: Colors.black,
                        ),
                      ],
                    ),
                    onPressed: Get.back,
                  ),
                ),
                SizedBox(
                  width: 42,
                  height: 34,
                  child: IconButton(
                    tooltip: '返回主页',
                    icon: const Icon(
                      FontAwesomeIcons.house,
                      size: 15,
                      color: Colors.white,
                      shadows: [
                        Shadow(
                          blurRadius: 1.5,
                          color: Colors.black,
                        ),
                      ],
                    ),
                    onPressed:
                        videoDetailController.plPlayerController.onCloseAll,
                  ),
                ),
                const Spacer(),
                _moreBtn(
                  Colors.white,
                  shadows: const [
                    Shadow(
                      blurRadius: 1.5,
                      color: Colors.black,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            right: 12,
            top: height - 70,
            child: const PlayIcon(),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  });

  Widget _moreBtn(Color color, {List<Shadow>? shadows}) => SizedBox(
    width: 42,
    height: 34,
    child: PopupMenuButton(
      padding: .zero,
      icon: Icon(
        size: 22,
        Icons.more_vert,
        color: color,
        shadows: shadows,
      ),
      itemBuilder: (BuildContext context) => <PopupMenuEntry>[
        PopupMenuItem(
          onTap: introController.viewLater,
          child: const Text('稍后再看'),
        ),
        if (videoDetailController.epId == null)
          PopupMenuItem(
            onTap: () => videoDetailController.showNoteList(context),
            child: const Text('查看笔记'),
          ),
        if (!videoDetailController.isFileSource)
          PopupMenuItem(
            onTap: () => videoDetailController.onDownload(this.context),
            child: const Text('缓存视频'),
          ),
        if (videoDetailController.cover.value.isNotEmpty)
          PopupMenuItem(
            onTap: () =>
                ImageUtils.downloadImg([videoDetailController.cover.value]),
            child: const Text('保存封面'),
          ),
        if (!videoDetailController.isFileSource && videoDetailController.isUgc)
          PopupMenuItem(
            onTap: videoDetailController.toAudioPage,
            child: const Text('听音频'),
          ),
        PopupMenuItem(
          onTap: () {
            if (!Accounts.main.isLogin) {
              SmartDialog.showToast('账号未登录');
            } else {
              PageUtils.reportVideo(videoDetailController.aid);
            }
          },
          child: const Text('举报'),
        ),
      ],
    ),
  );

  Widget plPlayer({
    bool isPipMode = false,
  }) => popScope(
    key: videoDetailController.videoPlayerKey,
    canPop:
        !isFullScreen &&
        !videoDetailController.plPlayerController.isDesktopPip &&
        (videoDetailController.horizontalScreen || _windowIsPortrait),
    onPopInvokedWithResult:
        videoDetailController.plPlayerController.onPopInvokedWithResult,
    child: Obx(
      () =>
          !videoDetailController.videoState.value ||
              !videoDetailController.autoPlay ||
              plPlayerController?.videoController == null
          ? const SizedBox.shrink()
          : PLVideoPlayer(
              plPlayerController: plPlayerController!,
              videoDetailController: videoDetailController,
              introController: introController,
              toolbarAnimCtr: videoDetailController.toolbarAnimCtr,
              headerControl: HeaderControl(
                controller: videoDetailController.plPlayerController,
                videoDetailCtr: videoDetailController,
                heroTag: heroTag,
              ),
              danmuWidget: isPipMode && pipNoDanmaku
                  ? null
                  : Obx(
                      () => AnimatedOpacity(
                        opacity: plPlayerController!.enableShowDanmaku.value
                            ? plPlayerController!.danmakuOpacity.value
                            : 0,
                        duration: const Duration(milliseconds: 100),
                        child: PlDanmaku(
                          isPipMode: isPipMode,
                          cid: videoDetailController.cid.value,
                          playerController: plPlayerController!,
                          isFullScreen: plPlayerController!.isFullScreen.value,
                          isFileSource: videoDetailController.isFileSource,
                        ),
                      ),
                    ),
              showEpisodes: showEpisodes,
              showViewPoints: showViewPoints,
            ),
    ),
  );

  late ThemeData theme;
  ColorScheme get colorScheme => theme.colorScheme;
  VideoLayoutType? _layoutType;
  bool get isPortrait => _layoutType == .V;
  bool isWindowMode = false;
  late EdgeInsets padding;

  Widget _layoutBuilder(
    BuildContext context,
    VideoLayoutConstraints layoutInfo,
  ) {
    final maxWidth = layoutInfo.maxWidth;
    final maxHeight = layoutInfo.maxHeight;
    final layoutType = layoutInfo.layoutType;

    _layoutType = layoutType;
    _windowIsPortrait = maxHeight >= maxWidth;
    isWindowMode =
        MaxScreenSize.isWindowMode(
          width: maxWidth * videoDetailController.uiScale,
          height: maxHeight * videoDetailController.uiScale,
        ) ||
        (OS.isHarmony && WindowFacts.isWindowMode);
    videoDetailController.plPlayerController.screenRatio = maxHeight / maxWidth;

    final isPipMode = videoDetailController.plPlayerController.isPipMode;

    if (isPortrait) {
      return Obx(() => _layoutV(isPipMode));
    }

    final appBar = PlatformUtils.isDesktop
        ? null
        : SimpleAppBar(
            height: _effectivePadding.top,
            brightness: colorScheme.brightness,
          );

    final showIntro =
        videoDetailController.isUgc && videoDetailController.showRelatedVideo;

    return Obx(
      () {
        _syncHarmonyAutoFullScreen(layoutType);
        final isFullScreen = _layoutFullScreen;
        final shouldShowSeasonPanel = _shouldShowSeasonPanel;
        return VideoLayout(
          layoutType: layoutType,
          appBar: removeAppBar(isFullScreen) ? null : appBar,
          player: videoPlayer(),
          body: MiniScaffold(
            key: videoDetailController.childKey,
            body: ScaffoldLayout(
              appBar: buildTabBar(
                introText: switch (layoutType) {
                  .HLH => '相关视频',
                  _ => null,
                },
                showIntro: switch (layoutType) {
                  .HLV => false,
                  .HLH => videoDetailController.isFileSource ? true : showIntro,
                  _ => true,
                },
                needIndicator: switch (layoutType) {
                  .HS => false,
                  _ => true,
                },
                shouldShowSeasonPanel: shouldShowSeasonPanel,
              ),
              body: layoutType == .HS
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: videoIntro(expandable: true)),
                        if (videoDetailController.showReply)
                          Expanded(child: videoReplyPanel()),
                        if (shouldShowSeasonPanel) Expanded(child: seasonPanel),
                      ],
                    )
                  : tabBarView(
                      controller: videoDetailController.tabCtr,
                      children: [
                        ?switch (layoutType) {
                          .HLH =>
                            videoDetailController.isFileSource
                                ? localIntroPanel()
                                : showIntro
                                ? KeepAliveWrapper(
                                    child: CustomScrollView(
                                      key: const PageStorageKey(
                                        CommonIntroController,
                                      ),
                                      controller: videoDetailController
                                          .effectiveIntroScrollCtr,
                                      slivers: [
                                        RelatedVideoPanel(
                                          key: videoRelatedKey,
                                          heroTag: heroTag,
                                        ),
                                      ],
                                    ),
                                  )
                                : null,
                          .SH || .SV => videoIntro(expandable: true),
                          .HS || .HLV || .V => null,
                        },
                        if (videoDetailController.showReply) videoReplyPanel(),
                        if (shouldShowSeasonPanel) seasonPanel,
                      ],
                    ),
            ),
          ),
          padding: _effectivePadding,
          isPortrait: isPortrait,
          isFullScreen: isFullScreen || isPipMode,
          intro: switch (layoutType) {
            .HLH => videoIntro(
              needRelated: false,
              needCtr: false,
              expandable: false,
            ),
            .HLV => videoIntro(expandable: true),
            _ => null,
          },
        );
      },
    );
  }

  Widget _builder() {
    return VideoLayoutBuilder(
      padding: _effectivePadding,
      theme: theme.hashCode,
      isVertical:
          enableVerticalExpand && videoDetailController.isVertical.value,
      horizontalScreen: videoDetailController.horizontalScreen,
      builder: _layoutBuilder,
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (videoDetailController.plPlayerController.isPipMode) {
      child = plPlayer(isPipMode: true);
    } else {
      child = enableVerticalExpand ? Obx(_builder) : _builder();
    }
    if (videoDetailController.plPlayerController.keyboardControl) {
      child = PlayerFocus(
        plPlayerController: videoDetailController.plPlayerController,
        introController: introController,
        onSendDanmaku: videoDetailController.showShootDanmakuSheet,
        canPlay: _canPlay,
        onSkipSegment: videoDetailController.onSkipSegment,
        child: child,
      );
    }
    child = Material(child: child);
    final Widget page = videoDetailController.plPlayerController.darkVideoPage
        ? Theme(data: theme, child: child)
        : child;
    // 首页卡片触发的一镜到底转场：非卡片入口时内部直接返回 page
    return VideoPageHeroTarget(tag: heroTag, child: page);
  }

  bool _canPlay() {
    if (videoDetailController.autoPlay) return true;
    handlePlay();
    return false;
  }

  Widget buildTabBar({
    bool needIndicator = true,
    String? introText,
    bool showIntro = true,
    VoidCallback? onTap,
    required bool shouldShowSeasonPanel,
  }) {
    final tabs = [
      if (showIntro)
        videoDetailController.isFileSource ? '离线视频' : introText ?? '简介',
      if (videoDetailController.showReply) '评论',
      if (shouldShowSeasonPanel) '播放列表',
    ];
    if (videoDetailController.tabCtr.length != tabs.length) {
      videoDetailController.tabCtr.dispose();
      videoDetailController.tabCtr = TabController(
        vsync: videoDetailController,
        length: tabs.length,
        initialIndex: tabs.isEmpty
            ? 0
            : videoDetailController.tabCtr.index.clamp(0, tabs.length - 1),
      );
    }

    Widget tabBar() {
      final flag = !needIndicator || tabs.length == 1;
      return TabBar(
        padding: .zero,
        dividerHeight: 0,
        labelPadding: .zero,
        dividerColor: Colors.transparent,
        controller: videoDetailController.tabCtr,
        indicator: flag ? const BoxDecoration() : null,
        labelColor: flag ? colorScheme.onSurface : null,
        labelStyle:
            TabBarTheme.of(context).labelStyle?.copyWith(fontSize: 13) ??
            const TextStyle(fontSize: 13),
        onTap: (value) {
          void animToTop() {
            if (onTap != null) {
              onTap();
              return;
            }
            String text = tabs[value];
            if (videoDetailController.isFileSource ||
                text == '简介' ||
                text == '相关视频') {
              videoDetailController.introScrollCtr?.animToTop();
            } else if (text.startsWith('评论')) {
              _videoReplyController.animateToTop();
            }
          }

          if (flag) {
            animToTop();
          } else if (!videoDetailController.tabCtr.indexIsChanging) {
            animToTop();
          }
        },
        tabs: tabs.map((text) {
          if (text == '评论') {
            return Obx(() {
              final count = _videoReplyController.count.value;
              return Tab(
                child: Text(
                  '评论${count == -1 ? '' : ' ${NumUtils.numFormat(count)}'}',
                  softWrap: false,
                  overflow: .visible,
                ),
              );
            });
          } else {
            return Tab(
              child: Text(text, softWrap: false, overflow: .visible),
            );
          }
        }).toList(),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.dividerColor.withValues(alpha: 0.1),
          ),
        ),
      ),
      child: SizedBox(
        height: 45,
        child: Row(
          children: [
            if (tabs.isEmpty)
              const Spacer()
            else
              Expanded(
                child: Align(
                  alignment: .centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: 96.0 * tabs.length),
                    child: tabBar(),
                  ),
                ),
              ),
            SizedBox(
              height: 32,
              child: TextButton(
                style: const ButtonStyle(
                  padding: WidgetStatePropertyAll(.zero),
                ),
                onPressed: videoDetailController.showShootDanmakuSheet,
                child: Text(
                  '发弹幕',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            SizedBox.square(
              dimension: 38,
              child: Obx(
                () {
                  final ctr = videoDetailController.plPlayerController;
                  final enableShowDanmaku = ctr.enableShowDanmaku.value;
                  return IconButton(
                    onPressed: () {
                      final newVal = !enableShowDanmaku;
                      ctr.enableShowDanmaku.value = newVal;
                      if (!ctr.tempPlayerConf) {
                        GStorage.setting.put(
                          SettingBoxKey.enableShowDanmaku,
                          newVal,
                        );
                      }
                    },
                    icon: Icon(
                      size: 22,
                      enableShowDanmaku
                          ? CustomIcons.dm_on
                          : CustomIcons.dm_off,
                      color: enableShowDanmaku
                          ? colorScheme.secondary
                          : colorScheme.outline,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 14),
          ],
        ),
      ),
    );
  }

  Widget _buildManualPlay() {
    if (!videoDetailController.autoPlay) {
      return VideoCoverLayout(
        cover: Obx(
          () => NetworkImgLayer.adaptive(
            quality: 60,
            type: .emote,
            isCacheWidth: true,
            src: videoDetailController.cover.value,
            fadeInDuration: const Duration(milliseconds: 120),
            placeHolder: () => VideoCardCoverPlaceholder(
              tag: heroTag,
              child: Center(child: Image.asset(Assets.loading)),
            ),
          ),
        ),
        playIcon: const PlayIcon(),
        toolbar: Row(
          children: [
            SizedBox(
              width: 42,
              height: 34,
              child: IconButton(
                tooltip: '返回',
                icon: const Icon(
                  FontAwesomeIcons.arrowLeft,
                  size: 15,
                  color: Colors.white,
                  shadows: _kIconShaows,
                ),
                onPressed: Get.back,
              ),
            ),
            SizedBox(
              width: 42,
              height: 34,
              child: IconButton(
                tooltip: '返回主页',
                icon: const Icon(
                  FontAwesomeIcons.house,
                  size: 15,
                  color: Colors.white,
                  shadows: _kIconShaows,
                ),
                onPressed: videoDetailController.plPlayerController.onCloseAll,
              ),
            ),
            const Spacer(),
            _moreBtn(Colors.white, shadows: _kIconShaows),
          ],
        ),
        onPlay: handlePlay,
      );
    }
    return const SizedBox.shrink();
  }

  Widget videoPlayer() {
    final isFullScreen = this.isFullScreen;

    Widget? overlay;
    if (isPortrait) {
      overlay = Builder(builder: _buildOverlayToolBar);
    } else {
      _clearOverlay();
    }

    return Stack(
      fit: .passthrough,
      clipBehavior: .none,
      children: [
        const Positioned.fill(
          child: ColoredBox(color: Colors.black, isAntiAlias: false),
        ),

        plPlayer(),

        Obx(_buildManualPlay),

        if (videoDetailController.plPlayerController.enableBlock ||
            videoDetailController.continuePlayingPart)
          Positioned(
            left: 16,
            top: 0,
            bottom: 0,
            width: MediaQuery.textScalerOf(context).scale(120),
            child: PlayerMenuLayout(
              isFullScreen: isFullScreen,
              child: AnimatedList(
                padding: EdgeInsets.zero,
                key: videoDetailController.listKey,
                reverse: true,
                shrinkWrap: true,
                initialItemCount: videoDetailController.listData.length,
                itemBuilder: (context, index, animation) =>
                    videoDetailController.buildItem(
                      videoDetailController.listData[index],
                      animation,
                    ),
              ),
            ),
          ),
        // Positioned(
        //   right: 16,
        //   bottom: 75,
        //   child: FilledButton.tonal(
        //     onPressed: () {
        //       videoDetailController.onAddItem(
        //         SegmentModel(
        //           uuid: '',
        //           segmentType:
        //               .values[Utils.random.nextInt(SegmentType.values.length)],
        //           segment: const (0, 0),
        //           skipType: .alwaysSkip,
        //         ),
        //       );
        //     },
        //     child: const Text('skip'),
        //   ),
        // ),
        // Positioned(
        //   right: 16,
        //   bottom: 120,
        //   child: FilledButton.tonal(
        //     onPressed: () {
        //       videoDetailController.onAddItem(2);
        //     },
        //     child: const Text('index'),
        //   ),
        // ),

        Obx(_buildSteinEdge),

        ?overlay,
      ],
    );
  }

  Widget _buildSteinItem(Choice item) {
    return FilledButton.tonal(
      style: FilledButton.styleFrom(
        shape: const RoundedRectangleBorder(
          borderRadius: .all(.circular(6)),
        ),
        backgroundColor: theme.colorScheme.secondaryContainer.withValues(
          alpha: 0.8,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 10,
        ),
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () {
        ugcIntroController.onChangeEpisode(item, isStein: true);
        videoDetailController.getSteinEdgeInfo(item.id);
      },
      child: Text(item.option!),
    );
  }

  Widget _buildSteinEdge() {
    if (videoDetailController.showSteinEdgeInfo.value) {
      try {
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: plPlayerController?.showControls.value == true ? 75 : 16,
            ),
            child: Wrap(
              spacing: 25,
              runSpacing: 10,
              children: videoDetailController
                  .steinEdgeInfo!
                  .edges!
                  .questions!
                  .first
                  .choices!
                  .map(_buildSteinItem)
                  .toList(),
            ),
          ),
        );
      } catch (e) {
        if (kDebugMode) debugPrint('build stein edges: $e');
        return const SizedBox.shrink();
      }
    }
    return const SizedBox.shrink();
  }

  Widget localIntroPanel({bool needCtr = true}) {
    return ScaffoldLayout(
      body: CustomScrollView(
        controller: needCtr
            ? videoDetailController.effectiveIntroScrollCtr
            : null,
        physics: !needCtr ? platformAlwaysClampingPhysics : null,
        key: const PageStorageKey(CommonIntroController),
        slivers: [
          SliverPadding(
            padding: .only(top: 7, bottom: padding.bottom + 100),
            sliver: const LocalIntroPanel(),
          ),
        ],
      ),
      fab: Padding(
        padding: .only(
          right: kFloatingActionButtonMargin,
          bottom: kFloatingActionButtonMargin + padding.bottom,
        ),
        child: FloatingActionButton(
          onPressed: localIntroController.jumpToCurr,
          child: const Icon(Icons.gps_fixed),
        ),
      ),
    );
  }

  Widget videoIntro({
    bool needRelated = true,
    bool needCtr = true,
    required bool expandable,
  }) {
    if (videoDetailController.isFileSource) {
      return localIntroPanel(needCtr: needCtr);
    }

    Widget child = CustomScrollView(
      key: const PageStorageKey(CommonIntroController),
      controller: needCtr
          ? videoDetailController.effectiveIntroScrollCtr
          : null,
      physics: !needCtr ? platformAlwaysClampingPhysics : null,
      slivers: [
        if (videoDetailController.isUgc) ...[
          UgcIntroPanel(
            key: videoIntroKey,
            heroTag: heroTag,
            showAiBottomSheet: showAiBottomSheet,
            showEpisodes: showEpisodes,
            onShowMemberPage: onShowMemberPage,
            isPortrait: isPortrait,
            expandable: expandable,
          ),
          if (needRelated && videoDetailController.showRelatedVideo) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: Style.safeSpace),
                child: Divider(
                  height: 1,
                  indent: 12,
                  endIndent: 12,
                  color: colorScheme.outline.withValues(alpha: .08),
                ),
              ),
            ),
            RelatedVideoPanel(key: videoRelatedKey, heroTag: heroTag),
          ],
        ] else
          PgcIntroPage(
            key: videoIntroKey,
            heroTag: heroTag,
            showEpisodes: showEpisodes,
            showIntroDetail: showIntroDetail,
            isPortrait: isPortrait,
          ),
        SliverToBoxAdapter(
          child: SizedBox(
            height:
                (videoDetailController.isPlayAll && !isPortrait
                    ? 80
                    : Style.safeSpace) +
                padding.bottom,
          ),
        ),
      ],
    );

    if (videoDetailController.isPlayAll) {
      child = IntroLayout(
        body: child,
        playlist: Padding(
          padding: .only(left: 12, right: 12, bottom: 12 + padding.bottom),
          child: Material(
            type: .transparency,
            child: InkWell(
              onTap: () => videoDetailController.showMediaListPanel(context),
              borderRadius: const .all(.circular(14)),
              child: Container(
                height: 54,
                padding: const .symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer.withValues(alpha: 0.95),
                  borderRadius: const .all(.circular(14)),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    const Icon(Icons.playlist_play, size: 24),
                    Expanded(
                      child: Text(
                        videoDetailController.watchLaterTitle,
                        style: TextStyle(
                          color: colorScheme.onSecondaryContainer,
                          fontWeight: .bold,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_up_rounded, size: 26),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return KeepAliveWrapper(child: child);
  }

  Widget get seasonPanel {
    if (videoDetailController.isUgc) return ugcSeasonPanel;
    return pgcSeasonPanel;
  }

  Widget get pgcSeasonPanel {
    Widget child = EpisodePanel(
      type: .pgc,
      isSidePanel: true,
      enableSlide: false,
      introController: introController,
    );
    if (pgcIntroController.pgcItem.hasSeasons) {
      child = Column(
        children: [
          Padding(
            padding: const .only(left: 12, top: 8, right: 12),
            child: Builder(
              builder: (context) => pgc.SeasonPanel(
                pgcController: pgcIntroController,
                onSeasonChanged: () {
                  if (context.mounted) (context as Element).markNeedsBuild();
                  final introState = videoIntroKey.currentState;
                  if (introState != null && introState.mounted) {
                    introState.setState(() {});
                  }
                },
              ),
            ),
          ),
          Expanded(child: child),
        ],
      );
    }
    return KeepAliveWrapper(child: child);
  }

  Widget get ugcSeasonPanel {
    final videoDetail = ugcIntroController.videoDetail.rawValue;
    // 与 _shouldShowSeasonPanel 用同一判据，避免"入口显示了但内容取不到"
    final sections = videoDetail.ugcSeason?.sections ?? const <SectionItem>[];
    final hasSeason = _hasRenderableSeason(sections);
    return KeepAliveWrapper(
      child: Column(
        children: [
          if (videoDetail.hasParts)
            if (hasSeason)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: PagePanel(
                  showList: false,
                  showEpisodes: showEpisodes,
                  ugcIntroController: ugcIntroController,
                ),
              )
            else
              Expanded(
                child: EpisodePanel(
                  type: .part,
                  isSidePanel: true,
                  enableSlide: false,
                  onReverse: () => onReversePlay(isSeason: false),
                  introController: introController,
                ),
              ),
          if (hasSeason) ...[
            if (videoDetail.hasParts) ...[
              const SizedBox(height: 8),
              Divider(
                height: 1,
                color: colorScheme.outline.withValues(alpha: 0.1),
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ugc.SeasonPanel(
                canTap: false,
                showEpisodes: showEpisodes,
                ugcIntroController: ugcIntroController,
              ),
            ),
            Expanded(
              child: EpisodePanel(
                type: .season,
                isSidePanel: true,
                enableSlide: false,
                onReverse: () => onReversePlay(isSeason: true),
                introController: introController,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget videoReplyPanel({bool isNested = false}) => VideoReplyPanel(
    key: videoReplyPanelKey,
    isNested: isNested,
    heroTag: heroTag,
  );

  // ai总结
  void showAiBottomSheet() {
    videoDetailController.childKey.currentState?.showBottomSheet(
      constraints: const BoxConstraints(),
      (context) =>
          AiConclusionPanel(item: ugcIntroController.aiConclusionResult!),
    );
  }

  void showIntroDetail(
    PgcInfoModel videoDetail,
    List<VideoTagItem>? videoTags,
  ) {
    videoDetailController.childKey.currentState?.showBottomSheet(
      constraints: const BoxConstraints(),
      (context) => PgcIntroPanel(
        item: videoDetail,
        videoTags: videoTags,
      ),
    );
  }

  void showEpisodes({EpisodeType? type, PgcEpisodeType? episodeType}) {
    final Widget child;
    if (type == null && !videoDetailController.isFileSource) {
      videoDetailController.showMediaListPanel(context);
      return;
    }
    final isModal = isFullScreen || videoDetailController.showVideoSheet;
    if (videoDetailController.isFileSource) {
      WidgetsBinding.instance.addPostFrameCallback(
        localIntroController.jumpToCurr,
      );
      child = SimpleScaffold(
        body: CustomScrollView(
          controller: videoDetailController.effectiveIntroScrollCtr,
          slivers: [
            SliverPadding(
              padding: .only(top: 7, bottom: padding.bottom + 100),
              sliver: const LocalIntroPanel(dismissOnChanged: true),
            ),
          ],
        ),
      );
    } else {
      child = EpisodePanel(
        type: type!,
        episodeType: episodeType,
        isSidePanel: false,
        enableSlide: !isModal,
        onReverse: () => onReversePlay(isSeason: type == .season),
        introController: introController,
      );
    }

    if (isModal) {
      PageUtils.showVideoBottomSheet(context, child: child);
    } else {
      videoDetailController.childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => child,
      );
    }
  }

  void onReversePlay({required bool isSeason}) {
    if (isSeason && videoDetailController.isPlayAll) {
      SmartDialog.showToast('当前为播放全部，合集不支持倒序');
      return;
    }

    final videoDetail = ugcIntroController.videoDetail.value;

    void updateIndex() {
      ugcIntroController.updateIndex(data: videoDetail, force: true);
    }

    if (isSeason) {
      if (!videoDetail.hasSeason) return;
      // reverse season
      final section =
          videoDetail.ugcSeason!.sections![ugcIntroController.sectionIndex];
      section
        ..isReversed = !section.isReversed
        ..episodes = section.episodes!.reversed.toList();

      if (!videoDetailController.plPlayerController.reverseFromFirst) {
        // keep current episode
        updateIndex();
      } else {
        // switch to first episode
        final episode = section.episodes!.first;
        if (episode.cid != videoDetailController.cid.value) {
          ugcIntroController.onChangeEpisode(episode);
        } else {
          updateIndex();
        }
      }
    } else {
      if (!videoDetail.hasParts) return;
      // reverse part
      videoDetail
        ..isPageReversed = !videoDetail.isPageReversed
        ..pages = videoDetail.pages!.reversed.toList();
      if (!videoDetailController.plPlayerController.reverseFromFirst) {
        // keep current episode
        updateIndex();
      } else {
        // switch to first episode
        final episode = videoDetail.pages!.first;
        if (episode.cid != videoDetailController.cid.value) {
          ugcIntroController.onChangeEpisode(episode);
        } else {
          updateIndex();
        }
      }
    }
  }

  void showViewPoints() {
    if (isFullScreen || videoDetailController.showVideoSheet) {
      final child = ViewPointsPage(
        enableSlide: false,
        videoDetailController: videoDetailController,
        plPlayerController: plPlayerController,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: videoDetailController.plPlayerController.darkVideoPage
            ? Theme(data: theme, child: child)
            : child,
      );
    } else {
      videoDetailController.childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => ViewPointsPage(
          videoDetailController: videoDetailController,
          plPlayerController: plPlayerController,
        ),
      );
    }
  }

  void onShowMemberPage(int mid) {
    videoDetailController.childKey.currentState?.showBottomSheet(
      constraints: const BoxConstraints(),
      dragHeight: 100,
      (context) => HorizontalMemberPage(
        mid: mid,
        videoDetailController: videoDetailController,
        ugcIntroController: ugcIntroController,
      ),
    );
  }
}
