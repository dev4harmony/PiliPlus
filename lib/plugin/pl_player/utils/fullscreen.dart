import 'dart:io' show Platform;

import 'package:PiliPlus/harmony_adapt/window/content_fullscreen.dart';
import 'package:PiliPlus/harmony_adapt/window/system_bars.dart';
import 'package:PiliPlus/harmony_adapt/harmony_channel.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:flutter/services.dart'
    show SystemChrome, SystemUiOverlay, MethodChannel, DeviceOrientation;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:os_type/os_type.dart';

/// 鸿蒙全屏且未移除播放页安全边距时，播控和弹幕的顶部避让值（逻辑像素，
/// 已按 uiScale 换算）。原生避让包含状态栏、挖孔和自由窗口自绘标题带。
///
/// 鸿蒙全屏的画面本身铺满窗口，页面不再预留顶部占位，故所有全屏都返回避让
/// 值：只让覆盖层（播控、弹幕）下移，避免被状态栏/挖孔/自绘标题带盖住。
double? harmonyDecorTopInset(
  BuildContext context, {
  required bool isFullScreen,
  required bool removeSafeArea,
}) {
  if (!OS.isHarmony || !isFullScreen || removeSafeArea) {
    return null;
  }
  final inset = HarmonyChannel.rootTopInset(context);
  return inset > 0 ? inset : null;
}

bool _isDesktopFullScreen = false;

Future<void> enterDesktopFullScreen({bool inAppFullScreen = false}) async {
  if (!inAppFullScreen && !_isDesktopFullScreen) {
    // 鸿蒙：自由窗口形态交给原生（记状态、可还原），失败回退 media_kit 旧通道。
    // nativeapi（WindowController 的底座）无鸿蒙实现，非鸿蒙桌面才能走下面。
    if (OS.isHarmony) {
      _isDesktopFullScreen = true;
      if (await enterContentFullScreen()) return;
      try {
        await const MethodChannel(
          'com.alexmercerind/media_kit_video',
        ).invokeMethod('Utils.EnterNativeFullscreen');
      } catch (_) {}
    } else {
      WindowController.instance.window?.isFullScreen = _isDesktopFullScreen =
          true;
    }
  }
}

@pragma('vm:notify-debugger-on-exception')
Future<void> exitDesktopFullScreen() async {
  if (_isDesktopFullScreen) {
    _isDesktopFullScreen = false;
    if (OS.isHarmony) {
      if (await exitContentFullScreen()) return;
      try {
        await const MethodChannel(
          'com.alexmercerind/media_kit_video',
        ).invokeMethod('Utils.ExitNativeFullscreen');
      } catch (_) {}
    } else {
      WindowController.instance.window?.isFullScreen = false;
    }
  }
}

List<DeviceOrientation>? _lastOrientation;
Future<void>? _setPreferredOrientations(List<DeviceOrientation> orientations) {
  if (_lastOrientation == orientations) {
    return null;
  }
  _lastOrientation = orientations;
  return SystemChrome.setPreferredOrientations(orientations);
}

/// 方向策略在鸿蒙上统一由 `OrientationPolicy` 决策（形态 + 页面 + 全屏），
/// 这里不再直接下发方向，避免两处写策略互相覆盖。
Future<void>? portraitUpMode() {
  if (OS.isHarmony) return null;
  return _setPreferredOrientations(const [.portraitUp]);
}

Future<void>? portraitDownMode() {
  if (OS.isHarmony) return null;
  return _setPreferredOrientations(const [.portraitDown]);
}

Future<void>? landscapeLeftMode() {
  if (OS.isHarmony) return null;
  return _setPreferredOrientations(const [.landscapeLeft]);
}

Future<void>? landscapeRightMode() {
  if (OS.isHarmony) return null;
  return _setPreferredOrientations(const [.landscapeRight]);
}

Future<void>? fullMode() {
  if (OS.isHarmony) return null;
  return _setPreferredOrientations(
    const [.portraitUp, .portraitDown, .landscapeLeft, .landscapeRight],
  );
}

bool _showSystemBar = true;
bool get showSystemBar_ => _showSystemBar;

/// 回前台或窗口恢复时绕过去重，按当前期望重新下发系统栏状态。
Future<void>? resyncSystemBars() {
  if (!OS.isHarmony) return null;
  return SystemBars.resync(hidden: !_showSystemBar);
}

Future<void>? hideSystemBar() {
  if (!_showSystemBar) {
    return null;
  }
  _showSystemBar = false;
  if (OS.isHarmony) return SystemBars.sync(hidden: true);
  return SystemChrome.setEnabledSystemUIMode(.immersiveSticky);
}

//退出全屏显示
Future<void>? showSystemBar() {
  if (_showSystemBar) {
    return null;
  }
  _showSystemBar = true;
  if (OS.isHarmony) return SystemBars.sync(hidden: false);
  return SystemChrome.setEnabledSystemUIMode(
    Platform.isAndroid && DeviceUtils.sdkInt < 29 ? .manual : .edgeToEdge,
    overlays: SystemUiOverlay.values,
  );
}