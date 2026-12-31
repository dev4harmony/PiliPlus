import 'dart:async';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// 锁定的鸿蒙 fork 通过这里提供平台视图的输出锁和已绑定的 wid。
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/ohos_video_controller/ohos_video_controller.dart';

/// 系统画中画接收 Flutter 纹理，主窗口的 HDR XComponent 无法随窗口迁移。
/// 仅临时替换 Video 监听的输出，原来的 Player、音轨和网络缓存继续使用。
/// 所有切换均由 PlayerRebuildQueue 串行调用。
class OhosPipTexture extends PlatformVideoController {
  OhosPipTexture._(this._video, this._original, this._handle)
    : super(_video.player, const VideoControllerConfiguration());

  // 使用本仓锁定的 media_kit_video 鸿蒙端已有的纹理管理接口。
  // 原平台视图不占用此 handle 的纹理。不要在普通纹理播放器上调用 Create。
  static const _channel = MethodChannel('com.alexmercerind/media_kit_video');
  static const _sdr = {
    'ohos-hdr-mode': 'no',
    'hdr-compute-peak': 'no',
    'target-prim': 'bt.709',
    'target-trc': 'bt.1886',
    'target-peak': 'auto',
    'tone-mapping': 'spline',
  };

  final VideoController _video;
  final OhosVideoController _original;
  final String _handle;
  final _hdr = <String, String>{};
  NativePlayer get _mpv => player.platform!.maybeAsNativePlayer;
  bool _detached = false;

  static Future<OhosPipTexture> attach(
    VideoController video, {
    required Future<void> Function() nextFrame,
  }) async {
    final original = video.notifier.value;
    if (original is! OhosVideoController ||
        !original.configuration.usePlatformView ||
        original.configuration.vo == null ||
        (original.rect.value?.isEmpty ?? true)) {
      throw StateError('HDR 平台视图未就绪');
    }
    final texture = OhosPipTexture._(
      video,
      original,
      (await video.player.handle).toString(),
    );
    try {
      await texture._attach(nextFrame);
      return texture;
    } catch (_) {
      await texture.detach(restore: true);
      rethrow;
    }
  }

  Future<void> _attach(Future<void> Function() nextFrame) async {
    final output = await _channel.invokeMapMethod<String, dynamic>(
      'VideoOutputManager.Create',
      {'handle': _handle},
    );
    final surface = (output?['wid'] as num?)?.toInt();
    final textureId = (output?['id'] as num?)?.toInt();
    if (surface == null || surface <= 0 || textureId == null || textureId < 0) {
      throw StateError('系统画中画纹理不可用');
    }
    id.value = textureId;
    await _resize();
    for (final key in _sdr.keys) {
      final value = await _mpv.getProperty(key);
      if (value.isEmpty) throw StateError('无法读取视频输出参数 $key');
      _hdr[key] = value;
    }

    // Video 卸载旧 XComponent 时会异步清空 vo，须先等它从树中移除，
    // 否则旧视图的 detach 会关掉刚刚接好的纹理输出。
    _video.notifier.value = this;
    await nextFrame();
    await _original.lock.synchronized(() async {
      if (_original.wid.value != null) {
        throw StateError('主窗口仍在使用 HDR 输出');
      }
      await _resize();
      _original.rect.addListener(_onSizeChanged);
      await _bindTexture(surface);
    });
  }

  Future<void> _bindTexture(int surface) async {
    final size = rect.value!;
    await _mpv.setProperty('vo', 'null');
    for (final option in _sdr.entries) {
      await _mpv.setProperty(option.key, option.value);
    }
    await _mpv.setProperty(
      'ohos-surface-size',
      '${size.width.round()}x${size.height.round()}',
    );
    await _mpv.setProperty('wid', surface.toString());
    await _mpv.setProperty('vo', _original.configuration.vo!);
    // 某些 mpv 版本仅记录属性写入失败，不向 Dart 抛异常。
    if (await _mpv.getProperty('ohos-hdr-mode') != 'no' ||
        await _mpv.getProperty('wid') != surface.toString() ||
        await _mpv.getProperty('vo') != _original.configuration.vo) {
      throw StateError('系统画中画输出切换失败');
    }
  }

  // 原控制器继续接收 videoParams，并按旋转和设备限制更新渲染尺寸。
  // 与它共用锁，避免尺寸回调落在纹理注销之后。
  void _onSizeChanged() {
    unawaited(
      _original.lock.synchronized(_resize).catchError((Object e) {
        debugPrint('[PlPlayer] PiP texture resize failed: $e');
      }),
    );
  }

  Future<void> _resize() async {
    final size = _original.rect.value;
    if (size == null || size.isEmpty || size == rect.value) return;
    await setSize(width: size.width.round(), height: size.height.round());
  }

  /// Video 的 rebuild 只开始创建 XComponent。等到新视图真的绑定了输出
  /// 才能结束切换，期间仍需保护播放状态。关闭小窗留在后台时没有帧可等。
  Future<void> waitForMainView({required bool Function() shouldWait}) async {
    final elapsed = Stopwatch()..start();
    while (shouldWait()) {
      final wid = _original.wid.value;
      if (wid != null &&
          wid > 0 &&
          await _mpv.getProperty('wid') == wid.toString() &&
          await _mpv.getProperty('vo') == _original.configuration.vo) {
        return;
      }
      if (elapsed.elapsedMilliseconds >= 1200) {
        throw StateError('主窗口 HDR 输出未就绪');
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  @override
  Future<void> setSize({int? width, int? height}) async {
    if (width == null || height == null || _detached) return;
    await _channel.invokeMethod<void>('VideoOutputManager.SetSurfaceSize', {
      'handle': _handle,
      'width': width.toString(),
      'height': height.toString(),
    });
    rect.value = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  }

  /// 返回主窗由原 Video 重新挂载 XComponent 并绑定新 wid。
  /// 换源或退出时只解除纹理，避免在即将销毁的播放器上重挂视图。
  Future<void> detach({required bool restore}) async {
    if (_detached) return;
    _detached = true;
    _original.rect.removeListener(_onSizeChanged);
    try {
      if (identical(_video.notifier.value, this)) {
        try {
          await _original.lock.synchronized(() async {
            await _mpv.setProperty('vo', 'null');
            if (restore) {
              for (final option in _hdr.entries) {
                await _mpv.setProperty(option.key, option.value);
              }
              if (await _mpv.getProperty('ohos-hdr-mode') !=
                  _hdr['ohos-hdr-mode']) {
                throw StateError('主窗口 HDR 参数恢复失败');
              }
            }
          });
        } finally {
          _video.notifier.value = restore ? _original : null;
        }
      }
    } finally {
      try {
        await _channel.invokeMethod<void>('VideoOutputManager.Dispose', {
          'handle': _handle,
        });
        // 与 fork 的纹理释放路径一致，留一帧让 raster 线程回收 GPU 资源。
        await Future<void>.delayed(const Duration(milliseconds: 16));
      } finally {
        dispose();
      }
    }
  }
}
