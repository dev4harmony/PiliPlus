import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// 锁定的鸿蒙 fork 通过这里提供平台视图的输出锁和已绑定的 wid。
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/ohos_video_controller/ohos_video_controller.dart';

/// 在原 HDR 视图上方临时显示系统画中画纹理。
///
/// 主窗口的 XComponent 始终挂载。卸载它会让 media_kit_video 清空 vo，
/// 随后再写 wid、恢复 vo，mpv 每一步都会重建视频链并精确 seek。
/// 与 fork 的平台视图热切换一致，正常往返都只改一次 wid。
class OhosPipTexture {
  OhosPipTexture._(this._original, this._handle, this._onLost);

  static const _channel = MethodChannel('com.alexmercerind/media_kit_video');
  static const _sdr = {
    'ohos-hdr-mode': 'no',
    'hdr-compute-peak': 'no',
    'target-prim': 'bt.709',
    'target-trc': 'bt.1886',
    'target-peak': 'auto',
    'tone-mapping': 'spline',
  };

  final OhosVideoController _original;
  final String _handle;
  final void Function() _onLost;
  final _hdr = <String, String>{};
  Player get player => _original.player;
  NativePlayer get _mpv => player.platform!.maybeAsNativePlayer;
  late final int textureId;
  late final int _surface;
  bool _detached = false;
  bool _failed = false;
  bool get failed => _failed;
  bool get hasMainSurface => (_original.wid.value ?? 0) > 0;
  bool _switchStarted = false;

  static Future<OhosPipTexture> attach(
    VideoController video, {
    required void Function() onLost,
  }) async {
    final original = video.notifier.value;
    if (original is! OhosVideoController ||
        !original.configuration.usePlatformView ||
        original.configuration.vo == null ||
        (original.rect.value?.isEmpty ?? true)) {
      throw StateError('HDR 平台视图未就绪');
    }
    final texture = OhosPipTexture._(
      original,
      (await video.player.handle).toString(),
      onLost,
    );
    try {
      await texture._attach();
      return texture;
    } catch (_) {
      await texture.detach(restore: true);
      rethrow;
    }
  }

  Future<void> _attach() async {
    final output = await _channel.invokeMapMethod<String, dynamic>(
      'VideoOutputManager.Create',
      {'handle': _handle},
    );
    final surface = (output?['wid'] as num?)?.toInt();
    final id = (output?['id'] as num?)?.toInt();
    if (surface == null || surface <= 0 || id == null || id < 0) {
      throw StateError('系统画中画纹理不可用');
    }
    _surface = surface;
    textureId = id;
    await _original.lock.synchronized(() async {
      await _resize();
      for (final key in _sdr.keys) {
        final value = await _mpv.getProperty(key);
        if (value.isEmpty) throw StateError('无法读取视频输出参数 $key');
        _hdr[key] = value;
      }
      _switchStarted = true;
      await _setColor(_sdr);
      await _bind(_surface);
      _original.rect.addListener(_onSizeChanged);
      _original.wid.addListener(_onMainSurfaceChanged);
    });
  }

  Future<void> _setColor(Map<String, String> options) async {
    for (final option in options.entries) {
      if (_hdr[option.key] != _sdr[option.key]) {
        await _mpv.setProperty(option.key, option.value);
      }
    }
    if (await _mpv.getProperty('ohos-hdr-mode') != options['ohos-hdr-mode']) {
      throw StateError('画面色彩模式切换失败');
    }
  }

  Future<void> _bind(int surface) async {
    if (await _mpv.getProperty('wid') != surface.toString()) {
      await _mpv.setProperty('wid', surface.toString());
    }
    // 仅原生 Surface 意外销毁导致 fork 已关闭输出时才重新启用 vo。
    var vo = await _mpv.getProperty('vo');
    if (vo == 'null') {
      await _mpv.setProperty('vo', _original.configuration.vo!);
      vo = await _mpv.getProperty('vo');
    }
    // 锁定的 mpv 对某些写入失败只记录日志。
    if (vo.isEmpty ||
        vo == 'null' ||
        await _mpv.getProperty('wid') != surface.toString()) {
      throw StateError('画面输出窗口切换失败');
    }
  }

  Future<void> _resize() async {
    // 原控制器继续按旋转和设备限制更新 mpv 的 ohos-surface-size。
    final size = _original.rect.value;
    if (size == null || size.isEmpty) throw StateError('视频尺寸未就绪');
    await _channel.invokeMethod<void>('VideoOutputManager.SetSurfaceSize', {
      'handle': _handle,
      'width': size.width.round().toString(),
      'height': size.height.round().toString(),
    });
  }

  void _onSizeChanged() => _schedule(_resize);

  // 例如系统换色时，原平台视图会被替换，fork 会把输出指回新的主窗口。
  // 等它处理完当前回调再接回纹理。返回时必须使用最新的主窗口 wid。
  void _onMainSurfaceChanged() => _schedule(() => _bind(_surface));

  /// 仅主窗被系统销毁后才需要等待。正常返回时原 wid 始终有效。
  Future<void> waitForMainView({required bool Function() shouldWait}) async {
    final elapsed = Stopwatch()..start();
    while (!hasMainSurface && shouldWait()) {
      if (elapsed.elapsedMilliseconds >= 1200) {
        throw StateError('主窗口 HDR 输出未就绪');
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  void _schedule(Future<void> Function() update) {
    scheduleMicrotask(() async {
      try {
        await _original.lock.synchronized(() async {
          if (!_detached && !_failed) await update();
        });
      } catch (error) {
        if (_detached || _failed) return;
        _failed = true;
        debugPrint('[PlPlayer] PiP texture update failed: $error');
        _onLost();
      }
    });
  }

  Future<void> detach({required bool restore}) async {
    if (_detached) return;
    _detached = true;
    _original.rect.removeListener(_onSizeChanged);
    _original.wid.removeListener(_onMainSurfaceChanged);
    try {
      if (_switchStarted) {
        await _original.lock.synchronized(() async {
          try {
            if (restore) {
              await _setColor(_hdr);
              final main = _original.wid.value;
              if (main != null && main > 0) {
                await _bind(main);
                return;
              }
            }
          } catch (_) {
            await _mpv.setProperty('vo', 'null');
            rethrow;
          }
          // 换源、退出或主窗口已销毁时，没有可交还的窗口。
          // 先让 mpv 停写纹理，再释放它。新窗口由 fork 的挂载回调接管。
          await _mpv.setProperty('vo', 'null');
        });
      }
    } finally {
      await _channel.invokeMethod<void>('VideoOutputManager.Dispose', {
        'handle': _handle,
      });
      // 给 raster 线程一帧回收已注销的纹理。
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }
}
