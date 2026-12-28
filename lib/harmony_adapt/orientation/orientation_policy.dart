import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:PiliPlus/harmony_adapt/device/device_form.dart';
import 'package:PiliPlus/harmony_adapt/device/horizontal_layout_mode.dart';
import 'package:PiliPlus/harmony_adapt/harmony_channel.dart';
import 'package:PiliPlus/harmony_adapt/orientation/harmony_orientation.dart';
import 'package:PiliPlus/harmony_adapt/window/window_facts.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart'
    show kScreenRatio;
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:os_type/os_type.dart';

/// 鸿蒙方向策略的唯一决策点。
///
/// 原则：应用不按设备型号硬编码，只按设备形态、页面类型、视频方向、窗口状态
/// 与系统旋转锁定声明「当前状态允许哪些方向」，具体朝向仍由系统按重力/智感/
/// 旋转锁决定。
///
/// 设备形态有两个方向事实（见 `HarmonyDeviceForm`）：
/// - [portraitForm]：细长竖屏（屏幕长宽比 ≥1.9 的手机 / 大折叠外屏），决定
///   **非播放页**锁竖屏与启动方向；
/// - [portraitPlayerForm]：播放页按手机竖屏形态处理（手机类设备且不是横屏
///   适配布局，含 Pura X 内屏 / Pura X View / 阔直板等宽屏手机，也含细长
///   手机与折叠外屏），决定**播放页**方向。
///
/// 两者分开：宽屏手机虽然不开横屏适配布局，非播放页仍然允许横屏；但播放页
/// 必须按手机形态处理，否则退出全屏后系统会保持横屏，出现「竖屏布局 + 横屏
/// 窗口」，且 `canPop` 的 `horizontalScreen || isPortrait` 不满足导致退不出页面。
///
/// 策略 = f(设备形态, 横屏适配模式, 页面类型, 当前视频方向, 是否全屏, 窗口方向/比例)：
///
/// | 形态 | 页面类型 | 视频方向 | 全屏 | 策略 |
/// | --- | --- | --- | --- | --- |
/// | 任意 | 非播放页（forceOn / 非 portraitForm） | - | - | [followSystem] |
/// | 任意 | 非播放页（forceOff / portraitForm） | - | - | [portraitFixed] |
/// | 非 portraitPlayerForm | 播放页（横屏/竖屏视频/方形屏/受限窗口） | 任意 | 任意 | [followSystem] |
/// | 非 portraitPlayerForm（长宽比 ≥1.2，非受限窗口） | 播放页 | 横屏视频 | 是（竖屏进入，锁开） | [landscapeOnly] |
/// | 非 portraitPlayerForm（长宽比 ≥1.2，非受限窗口） | 播放页 | 横屏视频 | 是（竖屏进入，锁关） | [userLandscape] |
/// | 非 portraitPlayerForm（长宽比 ≥1.2，非受限窗口） | 播放页 | 横屏视频 | 退全屏（竖屏进入且锁开） | [userPortrait] |
/// | 非 portraitPlayerForm（长宽比 ≥1.2，非受限窗口） | 播放页 | 横屏视频 | 退全屏（竖屏进入且锁关） | [followSystem] |
/// | portraitPlayerForm | 播放页（视频/直播） | 竖屏视频/竖屏直播流 | 任意 | [portraitFixed] |
/// | portraitPlayerForm | 播放页 | 横屏视频 | 否 | [userPortrait] |
/// | portraitPlayerForm | 播放页 | 横屏视频 | 是（锁关，窗口已是横屏） | [systemDecided] |
/// | portraitPlayerForm | 播放页 | 横屏视频 | 是（锁关，窗口是竖屏） | [userLandscape] |
/// | portraitPlayerForm | 播放页 | 横屏视频 | 是（锁开） | [landscapeOnly] |
///
/// 手机普通 UI 用 [portraitFixed]（`PORTRAIT`，固定正向竖屏），而不是
/// `AUTO_ROTATION_PORTRAIT`：后者允许 portrait + reverse portrait，用户把手
/// 机倒过来（180°，前摄在下方）时整个应用会跟着倒立。普通页面和竖屏视频
/// 固定正向竖屏；横屏视频全屏仍允许 180° 翻转。
///
/// 非全屏横屏视频（手机竖屏播放形态）保持 [userPortrait]（USER_ROTATION_PORTRAIT）：
/// 进入播放页 / 退出全屏时先转回正向竖屏，之后等下一次传感器变化再跟随。不能
/// 在视口刚变竖屏时补发 [systemDecided]，否则设备仍横置时会立即重新转横。
///
/// 非手机竖屏播放形态（平板 / 三折叠三屏 / 阔折叠内屏 / 手机强制启用横屏适配）
/// 在非受限/自由窗口且屏幕非近方形（长宽比 ≥ `kScreenRatio`）时：
/// - 进全屏前窗口已是横屏、或播放竖屏视频：保持 [followSystem]，横屏进、横屏出；
/// - 进全屏前窗口是竖屏且播放横屏视频：临时转横屏（锁开 [landscapeOnly]，锁关
///   [userLandscape]）；退出全屏时若系统旋转锁开启则发 [userPortrait] 显式恢复
///   竖屏，若旋转锁关闭则直接恢复 [followSystem]（横持留横屏双栏，竖持随传感器
///   回竖屏）。方形大折叠内屏与三折叠双屏态（长宽比 < 1.2）始终 [followSystem]。
///
/// 从竖屏进入的横屏全屏保持 [userLandscape]（USER_ROTATION_LANDSCAPE）：窗口
/// 转横后也等下一次传感器变化再跟随，避免竖向正置的设备刚进全屏就被拉回竖屏。
/// 从横屏自动进入全屏时使用 [systemDecided]（AUTO_ROTATION_UNSPECIFIED）。
/// 两种策略在直板机上都不包含反向竖屏，前摄朝下时保持横屏全屏；转回正向竖屏
/// 才自动退出全屏。
///
/// 竖屏视频在手机竖屏播放形态下锁竖向对齐 B 站：不论旋转锁定与设备方向，
/// 非全屏与全屏都保持正向竖向。该策略在**进入播放页、视频方向已知时**就生效
/// （由播放器尺寸回调同步），不是等进全屏才设，因此转动设备时窗口不会先转过
/// 去再被拉回来。
abstract final class OrientationPolicy {
  /// 细长竖屏形态（非播放页锁竖屏 / 启动方向用；原生按屏幕长宽比判定）。
  static bool _portraitForm = false;

  /// 播放页是否按手机竖屏形态处理（原生按 deviceType + 横屏适配布局判定）。
  static bool _portraitPlayerForm = false;

  /// 最上层是否播放页（/videoV、/liveRoom），由 ShellBarsObserver 维护。
  static bool _onPlayerPage = false;

  /// 播放器是否处于全屏。
  static bool _fullScreen = false;

  /// 是否从竖屏请求进入横屏全屏，需要保持 [userLandscape]。
  ///
  /// 窗口转横不能作为清除条件：设备仍竖向正置时立即切自动旋转，会被系统
  /// 马上拉回竖屏。保持临时横屏策略，下一次传感器变化再跟随。
  static bool _keepUserLandscape = false;

  /// 非手机竖屏播放形态（平板 / 三折叠三屏 / 阔折叠 / 手机强制横屏适配）是否
  /// 处于「从竖屏窗口发起的横屏视频临时全屏」会话。
  ///
  /// 只有该会话才在全屏期间主动请求横屏，并在退出全屏且旋转锁定开启时显式
  /// 发一次 [userPortrait] 恢复竖屏；原本横屏进入的全屏不会置位，进出都维持
  /// [followSystem]。
  static bool _tempLandscapeFullScreen = false;

  /// 从 [_tempLandscapeFullScreen] 退出全屏且系统旋转锁定开启时置位，用于在
  /// 播放页下发一次 [userPortrait] 恢复竖屏，直到离开播放页或再次全屏。
  static bool _restorePortraitAfterTempLandscape = false;

  /// `setFullScreen` 异步读系统旋转锁的代际，防止快速进出全屏时旧结果回写。
  static int _fullScreenTransitionGen = 0;

  /// 当前播放的视频/直播流是否为竖屏（由播放器解析尺寸后同步）。
  static bool _videoVertical = false;

  /// 系统「自动旋转」开关是否开启（旋转锁定关闭）。
  ///
  /// 影响横屏视频全屏与平板临时全屏退出的策略选择：锁关用 [userLandscape] /
  /// [systemDecided]（平板退出恢复 [followSystem]）；锁开用 [landscapeOnly]
  /// （仅横向两方向、不受锁控制，180° 翻转可用；平板退出发 [userPortrait]）。
  static bool _autoRotateEnabled = true;

  static HarmonyOrientationPolicy? _applied;
  static bool _initialized = false;

  // 测试注入钩子：生产环境均为 null，零运行时开销。
  static bool? _isHarmonyOverride;
  static HorizontalLayoutMode Function()? _horizontalLayoutModeOverride;
  static Size? Function()? _windowPhysicalSizeOverride;
  static Future<bool?> Function()? _autoRotateReaderOverride;
  static Future<void> Function(HarmonyOrientationPolicy)? _applyPolicyOverride;

  static bool get _isHarmony => _isHarmonyOverride ?? OS.isHarmony;

  static HorizontalLayoutMode get _horizontalLayoutMode =>
      _horizontalLayoutModeOverride?.call() ?? Pref.harmonyHorizontalLayoutMode;

  static bool get _inConstrainedWindow =>
      WindowFacts.isWindowMode || WindowFacts.isFreeWindowMode;

  /// 生效的「播放页按手机竖屏形态处理」：
  /// - 强制启用横屏适配：布局已是横屏双栏，播放页按平板形态处理；
  /// - 强制禁用横屏适配：布局与非播放页已退回手机竖屏形态，播放页同步按手机
  ///   形态处理，避免平板/折叠内屏在强制禁用模式下退出全屏卡横屏、退不出页面；
  /// - 自适应：沿用原生设备形态判定。
  static bool get _effectivePortraitPlayerForm =>
      switch (_horizontalLayoutMode) {
        HorizontalLayoutMode.forceOn => false,
        HorizontalLayoutMode.forceOff => true,
        HorizontalLayoutMode.adaptive => _portraitPlayerForm,
      };

  /// 当前状态下应有的策略。
  static HarmonyOrientationPolicy get current {
    // 非播放页：「横屏适配模式」优先——强制启用允许横屏，强制禁用锁竖屏；
    // 自适应时只有细长竖屏形态锁竖屏，宽屏手机（Pura X 内屏 / Pura X View /
    // 阔直板等）与平板仍然允许横屏。
    if (!_onPlayerPage) {
      return switch (_horizontalLayoutMode) {
        HorizontalLayoutMode.forceOn => .followSystem,
        HorizontalLayoutMode.forceOff => .portraitFixed,
        HorizontalLayoutMode.adaptive =>
          _portraitForm ? .portraitFixed : .followSystem,
      };
    }
    // 播放页：不是手机竖屏播放形态（平板 / 2in1 / 按横屏适配布局的折叠内屏、
    // 强制启用横屏适配等）。默认跟随系统；若从竖屏非方形屏进入横屏视频全屏，
    // 按旋转锁定状态临时转横，退出时锁开回竖、锁关直接恢复跟随系统。
    if (!_effectivePortraitPlayerForm) {
      if (!_inConstrainedWindow) {
        if (_fullScreen && _tempLandscapeFullScreen && !_videoVertical) {
          if (!_autoRotateEnabled) {
            return .landscapeOnly;
          }
          if (_keepUserLandscape) return .userLandscape;
          return _windowIsLandscape ? .systemDecided : .userLandscape;
        }
        if (!_fullScreen && _restorePortraitAfterTempLandscape) {
          return .userPortrait;
        }
      }
      return .followSystem;
    }
    // 竖屏视频（含竖屏直播流）：非全屏与全屏都锁正向竖向，对齐 B 站。
    if (_videoVertical) return .portraitFixed;
    // 横屏视频非全屏保持 USER_ROTATION_PORTRAIT：进入播放页 / 退出全屏时先
    // 转回正向竖屏，之后等下一次传感器变化再跟随。不能在视口刚变竖屏时立即
    // 改发 systemDecided，否则设备仍横置时系统会马上再次转横。
    if (!_fullScreen) return .userPortrait;
    // 横屏视频全屏：
    // - 旋转锁定关闭：从竖屏进入时保持临时横屏；从横屏进入时跟随系统决定的
    //   三向旋转。两者都允许横向 180° 翻转，不转到反向竖屏。
    // - 旋转锁定打开：仅横向两方向跟随（180° 翻转可用，但不会转竖屏退出，
    //   只能点按钮退出）
    // 受限窗口（分屏/悬浮窗/自由多窗）里系统忽略方向策略，保持原逻辑，不按
    // 旋转锁定状态切换，避免留下不同的待生效策略。
    if (!_inConstrainedWindow && !_autoRotateEnabled) {
      return .landscapeOnly;
    }
    // 从竖屏点击全屏后，窗口尺寸已经变横也不能立刻改发 systemDecided。
    if (_keepUserLandscape) return .userLandscape;
    // 已经是横屏时（例如用户转动设备后自动进全屏）交给系统决定方向，避免
    // 重选横屏默认朝向；否则先临时转横。
    return _windowIsLandscape ? .systemDecided : .userLandscape;
  }

  /// 当前全屏播放页是否不主动转屏——等价旧「不改变当前方向」。
  ///
  /// 横屏适配启用且未处于「竖屏发起的临时横屏全屏」会话时成立（平板横屏进
  /// 全屏、方形大折叠内屏、三折叠双屏态等）：进入全屏不等待视口旋转，避免
  /// 窗口不会旋转时白等超时才渲染全屏布局。
  static bool get keepCurrentOrientation =>
      !_effectivePortraitPlayerForm && !_tempLandscapeFullScreen;

  /// 非手机竖屏播放形态是否处于「从竖屏窗口发起的临时横屏全屏」会话。
  ///
  /// 用于提示播放页/直播间：锁关状态下将该会话设备立回竖屏时，允许自动退出
  /// 全屏回到竖屏布局。
  static bool get isTempLandscapeFullScreen => _tempLandscapeFullScreen;

  /// 当前非全屏播放页是否应向系统发一次「临时转竖屏」（USER_ROTATION_PORTRAIT）。
  /// 退出全屏后据此等待窗口真正变成竖屏，再切非全屏布局。
  static bool get isTemporaryPortrait => current == .userPortrait;

  static Size? get _windowPhysicalSize {
    final override = _windowPhysicalSizeOverride;
    if (override != null) return override();
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return null;
    return views.first.physicalSize;
  }

  /// 当前窗口是否已是横屏。按引擎上报的窗口尺寸判断，不读屏幕方向属性。
  static bool get _windowIsLandscape {
    final size = _windowPhysicalSize;
    if (size == null) return false;
    return size.width > size.height;
  }

  /// 当前屏幕（非受限/自由窗口下即主窗口）长宽比是否达到横屏全屏阈值。
  ///
  /// 沿用工程既有的 [kScreenRatio]（1.2）：
  /// - 方形大折叠内屏（Mate X 系列 ~1.09~1.12）、三折叠双屏态（~1.09）< 1.2，
  ///   保持 [followSystem] 不主动转屏；
  /// - 平板（1.5~1.78）、三折叠三屏态（~1.43）、阔折叠内屏（1.414）、强制启用
  ///   横屏适配的直板机（≥1.6）≥ 1.2，竖屏进横屏视频全屏自动转横。
  static bool get _windowAspectRatioAllowsLandscapeFullScreen {
    final size = _windowPhysicalSize;
    if (size == null) return false;
    final shortSide = math.min(size.width, size.height);
    if (shortSide <= 0) return false;
    final longSide = math.max(size.width, size.height);
    return longSide / shortSide >= kScreenRatio;
  }

  static Future<bool?> _readAutoRotateEnabled() {
    final override = _autoRotateReaderOverride;
    if (override != null) return override();
    return HarmonyChannel.getAutoRotateEnabled();
  }

  /// 启动时（首帧前）初始化：取设备形态并应用一次。
  static Future<void> init() async {
    if (!_isHarmony) return;
    HarmonyChannel.onDeviceFormChange = _onDeviceFormChanged;
    final form = await HarmonyChannel.getDeviceForm();
    // 原生 EntryAbility 在首帧前已按形态设过一次策略；这里拿到形态就再收口一次，
    // 拿不到（通道暂不可用）则不覆盖原生决策，等后续路由/形态事件再算。
    if (form != null) {
      // 横屏适配自动值也在这里落到 Dart 镜像，供 Pref.horizontalScreen 读取。
      HarmonyDeviceForm.update(
        portraitForm: form.portraitForm,
        portraitPlayerForm: form.portraitPlayerForm,
        horizontalLayout: form.horizontalLayout,
      );
      _portraitForm = form.portraitForm;
      _portraitPlayerForm = form.portraitPlayerForm;
    }
    // 手机竖屏播放形态（含平板强制禁用横屏适配）启动时预读一次旋转锁定状态；
    // 其它形态按需在进入/退出临时横屏全屏时读取，避免冷启动多一次通道往返。
    if (_effectivePortraitPlayerForm) {
      final autoRotate = await _readAutoRotateEnabled();
      if (autoRotate != null) {
        _autoRotateEnabled = autoRotate;
      }
    }
    _initialized = true;
    if (form != null) {
      await _sync(force: true);
    }
  }

  /// 原生推送：折叠/展开、内外屏切换。
  ///
  /// 横屏适配自动值由通道 handler 同步进 `HarmonyDeviceForm`；这里只处理方向
  /// 策略依赖的两个形态事实。
  static void _onDeviceFormChanged(
    bool portraitForm,
    bool portraitPlayerForm,
    bool horizontalLayout,
  ) {
    if (_portraitForm == portraitForm &&
        _portraitPlayerForm == portraitPlayerForm) {
      return;
    }
    _portraitForm = portraitForm;
    _portraitPlayerForm = portraitPlayerForm;
    if (!_fullScreen) {
      _tempLandscapeFullScreen = false;
      _restorePortraitAfterTempLandscape = false;
    } else if (_effectivePortraitPlayerForm) {
      _tempLandscapeFullScreen = false;
    }
    _sync();
  }

  /// 路由变化：最上层是否播放页。
  ///
  /// 离开播放页不会清空全屏标记：从全屏视频页压入新页面（如 UP 主主页）时
  /// 播放器仍处于全屏，返回后需要恢复对应的全屏策略；只有在播放页内退出全屏
  /// 才会通过 `_setFullScreen` 把标记置 false。
  static void setPlayerPage(bool value) {
    if (_onPlayerPage == value) return;
    _onPlayerPage = value;
    if (!value && !_fullScreen) {
      _restorePortraitAfterTempLandscape = false;
    }
    _sync();
  }

  /// 横屏适配模式变化：非播放页与播放页方向形态可能随之变化，重新下发策略。
  static void onHorizontalLayoutModeChanged() {
    if (!_fullScreen) {
      _tempLandscapeFullScreen = false;
      _restorePortraitAfterTempLandscape = false;
    } else if (_effectivePortraitPlayerForm) {
      _tempLandscapeFullScreen = false;
    }
    _sync(force: true);
  }

  /// 回前台时重新对账全屏方向策略，覆盖后台窗口重建、系统重置方向或在后台
  /// 切换控制中心旋转锁定的情况。横屏视频在旋转锁关闭时重新进入临时横屏，
  /// 等设备下一次传感器方向变化再跟随，不会因回前台时设备竖置而立即退全屏。
  static Future<void> onForeground() async {
    if (!_isHarmony || !_initialized || !_fullScreen) return;
    final needsLandscape =
        !_videoVertical &&
        !_inConstrainedWindow &&
        (_effectivePortraitPlayerForm || _tempLandscapeFullScreen);
    if (needsLandscape) {
      final autoRotate = await _readAutoRotateEnabled();
      if (!_fullScreen) return;
      if (autoRotate != null) {
        _autoRotateEnabled = autoRotate;
      }
      if (_autoRotateEnabled) {
        _keepUserLandscape = true;
      }
    }
    await _sync(force: true);
  }

  /// 进入全屏后窗口已真正变成横屏：按进入前的窗口方向收口策略。
  ///
  /// 从竖屏进入且旋转锁关闭时保持 [userLandscape]，否则竖向正置的设备会被
  /// 自动旋转立即拉回竖屏。原本已在横屏的全屏切到 [systemDecided]，避免设备
  /// 前摄朝下时转到反向竖屏。
  static void onLandscapeSettled() {
    if (_keepUserLandscape && _autoRotateEnabled) return;
    _sync(force: true);
  }

  /// 播放器解析出的视频/直播流方向变化。
  ///
  /// 竖屏视频在手机竖屏播放形态设备的播放页整页锁竖向（非全屏与全屏一致），
  /// 对齐 B 站：转动设备窗口不动、也不会先转过去再被拉回来。
  static void setVideoVertical(bool value) {
    if (_videoVertical == value) return;
    _videoVertical = value;
    _sync();
  }

  /// 播放器进出全屏；返回策略下发完成的 Future，供进入全屏后等待转向。
  static Future<void> setFullScreen(bool value) async {
    if (_fullScreen == value) return;
    final gen = ++_fullScreenTransitionGen;
    final effectivePortraitPlayer = _effectivePortraitPlayerForm;
    final inConstrainedWindow = _inConstrainedWindow;

    if (value) {
      final enteringTempLandscape =
          !effectivePortraitPlayer &&
          !_videoVertical &&
          !inConstrainedWindow &&
          !_windowIsLandscape &&
          _windowAspectRatioAllowsLandscapeFullScreen;
      _tempLandscapeFullScreen = enteringTempLandscape;
      _restorePortraitAfterTempLandscape = false;
      // 必须在请求转屏前记录窗口方向。窗口一旦变横，才据此判断是否刚进入全屏，
      // 就无法区分「从竖屏强制转横」和「用户转横后自动进入全屏」。
      _keepUserLandscape =
          (effectivePortraitPlayer || enteringTempLandscape) &&
          !_videoVertical &&
          !inConstrainedWindow &&
          !_windowIsLandscape;
      _fullScreen = true;
      // 只有需要按旋转锁定选横向策略的场景（手机竖屏播放形态，或非方形横屏
      // 适配设备从竖屏进入横屏视频全屏）且非受限窗口时读取旋转锁定；其它情况
      // （平板横屏全屏、方形大折叠、竖屏视频、分屏/悬浮窗/自由多窗）不做读取。
      if ((effectivePortraitPlayer || enteringTempLandscape) &&
          !_videoVertical &&
          !inConstrainedWindow) {
        final autoRotate = await _readAutoRotateEnabled();
        if (gen != _fullScreenTransitionGen) return;
        if (autoRotate != null) {
          _autoRotateEnabled = autoRotate;
        }
      }
      await _sync();
      return;
    }

    final wasTempLandscape = _tempLandscapeFullScreen;
    _tempLandscapeFullScreen = false;
    _keepUserLandscape = false;
    _fullScreen = false;
    if (wasTempLandscape && !effectivePortraitPlayer && !inConstrainedWindow) {
      final autoRotate = await _readAutoRotateEnabled();
      if (gen != _fullScreenTransitionGen) return;
      if (autoRotate != null) {
        _autoRotateEnabled = autoRotate;
      }
      // 系统旋转锁定开启时显式下发一次临时竖屏，恢复用户锁定的竖屏态；
      // 旋转锁定关闭时直接恢复 followSystem，顺应此刻握持方向（横持留在横屏
      // 双栏，竖持随传感器转回竖屏）。等待期间若已离开播放页则不再置位。
      _restorePortraitAfterTempLandscape =
          _onPlayerPage && !_autoRotateEnabled;
    } else {
      _restorePortraitAfterTempLandscape = false;
    }
    await _sync();
  }

  static Future<void> _sync({bool force = false}) async {
    if (!_isHarmony || !_initialized) return;
    final target = current;
    if (!force && target == _applied) return;
    _applied = target;
    final apply = _applyPolicyOverride ?? HarmonyOrientation.apply;
    await apply(target);
  }

  @visibleForTesting
  static void debugConfigureForTest({
    bool isHarmony = true,
    bool initialized = true,
    bool portraitForm = false,
    bool portraitPlayerForm = false,
    bool autoRotateEnabled = true,
    HorizontalLayoutMode Function()? horizontalLayoutMode,
    Size? Function()? windowPhysicalSize,
    Future<bool?> Function()? autoRotateReader,
    Future<void> Function(HarmonyOrientationPolicy)? applyPolicy,
  }) {
    debugReset();
    _isHarmonyOverride = isHarmony;
    _initialized = initialized;
    _portraitForm = portraitForm;
    _portraitPlayerForm = portraitPlayerForm;
    _autoRotateEnabled = autoRotateEnabled;
    _horizontalLayoutModeOverride = horizontalLayoutMode;
    _windowPhysicalSizeOverride = windowPhysicalSize;
    _autoRotateReaderOverride = autoRotateReader;
    _applyPolicyOverride = applyPolicy;
  }

  @visibleForTesting
  static void debugOnDeviceFormChanged({
    required bool portraitForm,
    required bool portraitPlayerForm,
    required bool horizontalLayout,
  }) => _onDeviceFormChanged(portraitForm, portraitPlayerForm, horizontalLayout);

  @visibleForTesting
  static void debugReset() {
    _portraitForm = false;
    _portraitPlayerForm = false;
    _onPlayerPage = false;
    _fullScreen = false;
    _keepUserLandscape = false;
    _tempLandscapeFullScreen = false;
    _restorePortraitAfterTempLandscape = false;
    _fullScreenTransitionGen = 0;
    _videoVertical = false;
    _autoRotateEnabled = true;
    _applied = null;
    _initialized = false;
    _isHarmonyOverride = null;
    _horizontalLayoutModeOverride = null;
    _windowPhysicalSizeOverride = null;
    _autoRotateReaderOverride = null;
    _applyPolicyOverride = null;
  }
}
