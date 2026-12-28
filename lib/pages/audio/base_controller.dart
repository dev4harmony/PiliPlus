import 'dart:async' show Timer, StreamSubscription;

import 'package:PiliPlus/pages/setting/models/play_settings.dart'
    show kMaxVolume;
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/media_kit_state.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart'
    show shutdownTimerService;
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart' show playerHeaders;
import 'package:flutter/widgets.dart'
    show AnimationController, TickerProvider, BuildContext;
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';

mixin BaseAudioController<T>
    on GetxController, TickerProvider, BlockConfigMixin, BlockMixin {
  bool hasInit = false;
  // 首次拉起媒体是否自动播放（跨设备接续恢复暂停状态时为 false）
  bool _autoplayOnOpen = true;
  @override
  Player? player;
  List<StreamSubscription>? subscriptions;

  int? index;
  List<T>? playlist;
  final audioItem = Rxn<T>();

  Duration? start;
  VideoDetailController? videoDetailController;

  late bool isDragging = false;
  final RxInt position = RxInt(0);
  final RxInt duration = RxInt(0);

  Timer? _statusTimer;
  double? _lastVolume;
  late double speed = 1.0;
  PlayerStatus playerStatus = .paused;
  late final RxDouble desktopVolume = RxDouble(Pref.desktopVolume);
  late final Rx<PlayRepeat> playMode = Pref.audioPlayMode.obs;
  StreamSubscription<PlayRepeat>? _playModeSub;
  Future<void> Function(PlayRepeat)? _savedOnRepeatModeChanged;

  /// 自动续播抑制窗口：单曲/列表循环播完瞬间不上报暂停/完成，
  /// 避免鸿蒙后台连续任务被停（第二遍播几秒后被系统冻结/杀掉）。
  DateTime? _suppressPauseUntil;

  bool get _suppressPauseReport =>
      _suppressPauseUntil != null &&
      DateTime.now().isBefore(_suppressPauseUntil!);

  bool get _autoContinue =>
      playMode.value == PlayRepeat.singleCycle ||
      playMode.value == PlayRepeat.listCycle;

  late final AnimationController animController;

  void didChangeDependencies(BuildContext context) {}

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    start = args['start'];
    _autoplayOnOpen = args['autoplay'] ?? true;
    if (args['heroTag'] case String heroTag) {
      try {
        videoDetailController = Get.find<VideoDetailController>(tag: heroTag);
      } catch (_) {}
    }

    final handler = videoPlayerServiceHandler;
    if (handler != null) {
      handler
        ..onPlay = onPlay
        ..onPause = onPause
        ..onSeek = onSeek
        ..onSkipToNext = playNext
        ..onSkipToPrevious = playPrev
        ..hasEpisodes = (() => playlist != null && playlist!.length > 1);
      // 循环模式：应用→播控中心（实况窗图标），播控中心→应用（点按钮切换）
      _savedOnRepeatModeChanged = handler.onRepeatModeChanged;
      handler.onRepeatModeChanged = (repeat) async {
        playMode.value = repeat;
        GStorage.setting.put(SettingBoxKey.audioPlayMode, repeat.index);
      };
      handler.updateRepeatMode(playMode.value);
      _playModeSub = playMode.listen(
        (m) => videoPlayerServiceHandler?.updateRepeatMode(m),
      );
    }

    animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );

    if (shutdownTimerService.isActive) {
      shutdownTimerService
        ..onPause = onPause
        ..isPlaying = isPlaying;
    }
  }

  void setSpeed(double value) {
    if (player case final player?) {
      speed = value;
      player.setRate(value);
      updatePlaybackState();
    }
  }

  void toggleVolume() {
    if (_lastVolume == null) {
      _lastVolume = desktopVolume.value;
      setVolume(0, clearLastVolme: false);
    } else {
      setVolume(_lastVolume!);
    }
  }

  void setVolume(double volume, {bool clearLastVolme = true}) {
    if (clearLastVolme) {
      _lastVolume = null;
    }
    desktopVolume.value = volume;
    player?.setVolume(volume * 100);
  }

  void syncVolume([_]) {
    final volume = desktopVolume.value;
    PlPlayerController.instance
      ?..volume.value = volume
      ..videoPlayerController?.setVolume(volume * 100);
    GStorage.setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
  }

  void startStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = Timer(
      const Duration(milliseconds: 500),
      updatePlaybackState,
    );
  }

  void stopStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = null;
  }

  bool isPlaying() {
    return player?.state.playing ?? false;
  }

  Future<void> onPlay() async {
    if (player == null) return;
    await player!.play();
    await audioSessionHandler?.setActive(true);
  }

  Future<void> onPause() async {
    if (player == null) return;
    await player!.pause();
    await audioSessionHandler?.setActive(false);
  }

  Future<void>? playOrPause() {
    if (player == null) return null;
    if (player!.state.playing) {
      return onPause();
    } else {
      return onPlay();
    }
  }

  @override
  Future<void>? onSeek(Duration duration) {
    updatePlaybackState(position: duration);
    return player?.seek(duration);
  }

  void updateCurrItem(T item) {
    audioItem.value = item;
  }

  Future<void> onOpenMedia(String url, {bool grpc = true}) async {
    await _initPlayerIfNeeded();
    if (player == null) return;
    final Map<String, String>? httpHeaders;
    if (isFileSource) {
      httpHeaders = null;
    } else {
      final (String userAgent, String? referer) = playerHeaders(grpc);
      httpHeaders = {
        'user-agent': userAgent,
        'referer': ?referer,
      };
    }
    final autoplay = _autoplayOnOpen;
    _autoplayOnOpen = true;
    await player!.open(
      Media(
        url,
        start: start,
        httpHeaders: httpHeaders,
      ),
      play: false,
    );
    if (autoplay) {
      await onPlay();
    }
    start = null;
  }

  void updatePlaybackState({Duration? position, String? debugLabel}) {
    // 鸿蒙：自动续播/自然播完的抑制窗口内不上报暂停、完成等非播放态，
    // 避免后台连续播放任务被系统冻结（详见 _suppressPauseUntil/_autoContinue）
    if (playerStatus != .playing) {
      if (_suppressPauseReport) return;
      if (playerStatus == .paused &&
          _autoContinue &&
          this.duration.value > 2 &&
          this.position.value >= this.duration.value - 2) {
        return;
      }
    }
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      false,
      false,
      position: position ?? player?.state.position ?? .zero,
      speed: speed,
      debugLabel: debugLabel,
    );
  }

  Future<void> _initPlayerIfNeeded() async {
    if (hasInit) return;
    hasInit = true;
    assert(player == null, subscriptions = null);
    // libmpv 未能加载时（见 services/media_kit_state.dart），构造 Player 只会
    // 抛出语义不明的原生异常。直接给出可读原因，由上层提示「播放器不可用」。
    if (!mediaKitReady) {
      throw StateError('播放器组件未能初始化（libmpv 加载失败）');
    }
    player = Player(
      configuration: PlayerConfiguration(
        // 上游用 PlayerConfiguration(options:)，鸿蒙的 media_kit fork 没有这个
        // 字段，仍在 ready 回调里逐条 setProperty。
        ready: () async {
          final platform = player?.platform;
          if (platform is! NativePlayer) return;
          await platform.setProperty('volume-max', kMaxVolume.toString());
          await platform.setProperty(
            'volume',
            PlatformUtils.isDesktop
                ? (desktopVolume.value * 100).toString()
                : Pref.playerVolume.toString(),
          );
          for (final entry in Pref.initBuffer().entries) {
            await platform.setProperty(entry.key, entry.value);
          }
        },
      ),
    );
    if (isClosed) {
      player!.dispose();
      player = null;
      return;
    }
    final stream = player!.stream;
    subscriptions = [
      stream.position.listen((position) {
        if (isDragging) return;
        final seconds = position.inSeconds;
        if (seconds != this.position.value) {
          if (seconds == 0 && playerStatus.isPlaying) {
            updatePlaybackState(position: position);
          }
          this.position.value = seconds;
          videoDetailController?.playedTime = position;
        }
      }),
      stream.duration.listen((duration) {
        this.duration.value = duration.inSeconds;
      }),
      stream.playing.listen((playing) {
        if (playing) {
          animController.forward();
          playerStatus = .playing;
          stopStatusTimer();
          updatePlaybackState();
        } else {
          animController.reverse();
          playerStatus = .paused;
          startStatusTimer();
        }
      }),
      stream.buffering.listen((bool buffering) {
        if (!playerStatus.isCompleted) {
          stopStatusTimer();
          updatePlaybackState();
        }
      }),
      stream.completed.listen((completed) {
        videoDetailController?.playedTime = player!.state.duration;
        if (completed) {
          playerStatus = .completed;
          startStatusTimer();
          if (_autoContinue) {
            // 自动续播：进入抑制窗口，不向播控中心上报完成/停止
            _suppressPauseUntil = DateTime.now().add(
              const Duration(seconds: 6),
            );
          }
          if (shutdownTimerService.isWaiting) {
            shutdownTimerService.handleWaiting();
          } else {
            switch (playMode.value) {
              case .pause:
                break;
              case .listOrder:
                playNext();
                break;
              case .singleCycle:
                onPlay();
                break;
              case .listCycle:
                if (!playNext()) {
                  if (index != null && index != 0 && playlist != null) {
                    playIndex(0);
                  } else {
                    onPlay();
                  }
                }
                break;
              case .autoPlayRelated:
            }
          }
        }
      }),
    ];
  }

  bool playPrev();

  bool playNext();

  void playIndex(int index);

  @override
  BlockConfigMixin get blockConfig => this;

  @override
  int get currPosInMilliseconds => player?.state.position.inMilliseconds ?? 0;

  @override
  int? get timeLength => player?.state.duration.inMilliseconds ?? 0;

  @override
  bool get autoPlay => true;

  @override
  bool get preInitPlayer => true;

  @override
  void onClose() {
    stopStatusTimer();
    shutdownTimerService
      ..onPause = null
      ..isPlaying = null
      ..reset();
    videoPlayerServiceHandler
      ?..onVideoDetailDispose(hashCode.toString())
      ..onPlay = null
      ..onPause = null
      ..onSeek = null
      ..onSkipToNext = null
      ..onSkipToPrevious = null
      ..hasEpisodes = null
      ..onRepeatModeChanged = _savedOnRepeatModeChanged
      ..clearIfNeeded();
    _playModeSub?.cancel();
    _playModeSub = null;
    subscriptions?.forEach((e) => e.cancel());
    subscriptions?.clear();
    subscriptions = null;
    player?.dispose();
    player = null;
    animController.dispose();
    videoDetailController = null;
    super.onClose();
  }
}
