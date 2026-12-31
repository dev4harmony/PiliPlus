import 'package:PiliPlus/plugin/pl_player/utils/ohos_pip_texture.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/ohos_video_controller/ohos_video_controller.dart';
import 'package:synchronized/synchronized.dart';

const _channel = MethodChannel('com.alexmercerind/media_kit_video');
const _create = 'VideoOutputManager.Create';
const _resize = 'VideoOutputManager.SetSurfaceSize';
const _dispose = 'VideoOutputManager.Dispose';
const _size = Rect.fromLTWH(0, 0, 1920, 1080);
const _hdr = {
  'ohos-hdr-mode': 'auto',
  'hdr-compute-peak': 'yes',
  'target-prim': 'auto',
  'target-trc': 'auto',
  'target-peak': '1000',
  'tone-mapping': 'auto',
};

class _Mpv extends Fake implements NativePlayer {
  final options = {..._hdr, 'wid': '99', 'vo': 'gpu-next'};
  final writes = <String>[];
  final unexpected = <Symbol>[];
  bool rejectTexture = false;

  @override
  Future<int> get handle async => 123;

  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async => options[property] ?? '';

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    writes.add('$property=$value');
    if (rejectTexture && property == 'wid') return;
    options[property] = value;
  }

  // 只允许读取 handle 和切换输出参数。即使调用方捕获了异常，也能检测到
  // open、stop、play、pause 或 dispose 等影响播放的操作。
  @override
  dynamic noSuchMethod(Invocation invocation) {
    unexpected.add(invocation.memberName);
    return super.noSuchMethod(invocation);
  }
}

class _Output extends PlatformVideoController implements OhosVideoController {
  _Output(super.player, super.configuration) {
    rect.value = _size;
  }

  @override
  Future<void> setSize({int? width, int? height}) async {}

  @override
  final lock = Lock();
  @override
  final wid = ValueNotifier<int?>(null);
  @override
  void dispose() {
    wid.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Video extends Fake implements VideoController {
  _Video(_Output original)
    : player = original.player,
      notifier = ValueNotifier<PlatformVideoController?>(original);

  @override
  final Player player;
  @override
  final ValueNotifier<PlatformVideoController?> notifier;
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late _Mpv mpv;
  late _Output original;
  late _Video video;
  late List<MethodCall> calls;
  late Map<String, int>? result;

  setUp(() {
    mpv = _Mpv();
    original = _Output(
      Player(platformPlayer: mpv),
      const VideoControllerConfiguration(
        usePlatformView: true,
        vo: 'gpu-next',
        ohosHdrMode: 'auto',
        ohosHdrTargetPeak: 1000,
      ),
    );
    video = _Video(original);
    calls = [];
    result = {'id': 7, 'wid': 42};
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      expect(call.arguments['handle'], '123');
      return call.method == _create ? result : null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
    video.notifier.dispose();
    original.dispose();
    expect(mpv.unexpected, isEmpty);
  });

  void expectRestored() {
    expect(video.notifier.value, same(original));
    for (final option in _hdr.entries) {
      expect(mpv.options[option.key], option.value, reason: option.key);
    }
    expect(calls.map((call) => call.method), [_create, _resize, _dispose]);
  }

  test('HDR ↔ PiP replaces only the video output on the same player', () async {
    final texture = await OhosPipTexture.attach(
      video,
      nextFrame: () async {
        expect(video.notifier.value, isA<OhosPipTexture>());
        expect(mpv.writes, isEmpty);
      },
    );
    expect(texture.player, same(original.player));
    expect(video.notifier.value, same(texture));
    expect(texture.id.value, 7);
    expect(texture.rect.value, _size);
    expect(calls[1].arguments, {
      'handle': '123',
      'width': '1920',
      'height': '1080',
    });
    expect(mpv.writes.first, 'vo=null');
    expect(mpv.writes.last, 'vo=gpu-next');
    expect(mpv.options['wid'], '42');
    expect(mpv.options['ohos-surface-size'], '1920x1080');
    expect(mpv.options['ohos-hdr-mode'], 'no');
    expect(mpv.options['target-prim'], 'bt.709');
    expect(mpv.options['target-trc'], 'bt.1886');
    expect(mpv.options['target-peak'], 'auto');

    await texture.detach(restore: true);
    await texture.detach(restore: true);
    expectRestored();
  });

  test('SDR output never allocates a second texture', () async {
    final sdr = _Output(
      original.player,
      const VideoControllerConfiguration(vo: 'gpu-next', ohosHdrMode: 'no'),
    );
    addTearDown(sdr.dispose);
    video.notifier.value = sdr;
    await expectLater(
      OhosPipTexture.attach(video, nextFrame: () async {}),
      throwsStateError,
    );
    expect(video.notifier.value, same(sdr));
    expect(calls, isEmpty);
    expect(mpv.writes, isEmpty);
  });

  test('native allocation failure leaves the HDR output intact', () async {
    result = null;
    await expectLater(
      OhosPipTexture.attach(video, nextFrame: () async {}),
      throwsStateError,
    );
    expect(video.notifier.value, same(original));
    expect(calls.map((call) => call.method), [_create, _dispose]);
    expect(mpv.writes, isEmpty);
  });

  test(
    'a frame failure after mounting releases the temporary texture',
    () async {
      final error = StateError('interrupted frame');
      await expectLater(
        OhosPipTexture.attach(
          video,
          nextFrame: () {
            expect(video.notifier.value, isA<OhosPipTexture>());
            return Future<void>.error(error);
          },
        ),
        throwsA(same(error)),
      );
      expectRestored();
    },
  );

  test('a silently rejected surface binding rolls back SDR settings', () async {
    mpv.rejectTexture = true;
    await expectLater(
      OhosPipTexture.attach(video, nextFrame: () async {}),
      throwsStateError,
    );
    expectRestored();
  });

  test('abandoning the source does not remount the old HDR view', () async {
    final texture = await OhosPipTexture.attach(video, nextFrame: () async {});
    await texture.detach(restore: false);
    expect(video.notifier.value, isNull);
    expect(mpv.options['vo'], 'null');
    expect(calls.map((call) => call.method), [_create, _resize, _dispose]);
  });

  test('a late platform view cannot overwrite a new texture', () async {
    original.wid.value = 99;
    await expectLater(
      OhosPipTexture.attach(video, nextFrame: () async {}),
      throwsStateError,
    );
    expect(mpv.writes, isNot(contains('wid=42')));
    expectRestored();
  });

  test('the texture follows source geometry only while mounted', () async {
    final texture = await OhosPipTexture.attach(video, nextFrame: () async {});
    const portrait = Rect.fromLTWH(0, 0, 1080, 1920);
    original.rect.value = portrait;
    await original.lock.synchronized(() {});
    expect(texture.rect.value, portrait);
    await texture.detach(restore: true);
    original.rect.value = _size;
    await original.lock.synchronized(() {});
    expect(calls.map((call) => call.method), [
      _create,
      _resize,
      _resize,
      _dispose,
    ]);
  });

  test('return waits for the new HDR surface and active output', () async {
    final texture = await OhosPipTexture.attach(video, nextFrame: () async {});
    await texture.detach(restore: true);
    var checks = 0;
    await texture.waitForMainView(
      shouldWait: () {
        checks++;
        if (checks == 2) {
          original.wid.value = 100;
          mpv.options['wid'] = '100';
        }
        if (checks == 3) mpv.options['vo'] = 'gpu-next';
        return true;
      },
    );
    expect(checks, 3);
    expectRestored();
  });

  test('closing in the background skips waiting for a new surface', () async {
    final texture = await OhosPipTexture.attach(video, nextFrame: () async {});
    await texture.detach(restore: true);
    await texture.waitForMainView(shouldWait: () => false);
    expectRestored();
  });
}
