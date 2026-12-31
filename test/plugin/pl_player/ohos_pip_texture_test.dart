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
  String? rejectedWid;

  @override
  bool disposed = false;

  Iterable<String> get outputWrites =>
      writes.where((e) => e.startsWith('wid=') || e.startsWith('vo='));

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
    if (property == 'wid' && value == rejectedWid) return;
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
  final wid = ValueNotifier<int?>(99);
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
  late int lost;
  String? voAtDispose;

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
    lost = 0;
    voAtDispose = null;
    result = {'id': 7, 'wid': 42};
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      expect(call.arguments['handle'], '123');
      if (call.method == _dispose) voAtDispose = mpv.options['vo'];
      return call.method == _create ? result : null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
    video.notifier.dispose();
    original.dispose();
    expect(mpv.unexpected, isEmpty);
  });

  Future<OhosPipTexture> attach() =>
      OhosPipTexture.attach(video, onLost: () => lost++);

  // 平台视图可能在刚退出输出锁后才通知 wid 变化，先等监听器排队。
  Future<void> flushChanges() async {
    await Future<void>.delayed(Duration.zero);
    await original.lock.synchronized(() {});
  }

  void expectRestored({int wid = 99}) {
    expect(video.notifier.value, same(original));
    expect(original.wid.value, wid);
    expect(mpv.options['wid'], wid.toString());
    expect(mpv.options['vo'], 'gpu-next');
    for (final option in _hdr.entries) {
      expect(mpv.options[option.key], option.value, reason: option.key);
    }
    expect(calls.map((call) => call.method), [_create, _resize, _dispose]);
  }

  test(
    'HDR ↔ PiP keeps the platform view and repoints wid once each way',
    () async {
      var replacements = 0;
      video.notifier.addListener(() => replacements++);
      final texture = await attach();
      expect(texture.player, same(original.player));
      expect(video.notifier.value, same(original));
      expect(original.wid.value, 99);
      expect(texture.textureId, 7);
      expect(texture.failed, isFalse);
      expect(calls[1].arguments, {
        'handle': '123',
        'width': '1920',
        'height': '1080',
      });
      expect(mpv.outputWrites, ['wid=42']);
      expect(mpv.options['wid'], '42');
      expect(mpv.options['ohos-hdr-mode'], 'no');
      expect(mpv.options['target-prim'], 'bt.709');
      expect(mpv.options['target-trc'], 'bt.1886');
      expect(mpv.options['target-peak'], 'auto');

      await texture.detach(restore: true);
      await texture.waitForMainView(
        shouldWait: () => throw StateError('不应等待主窗口'),
      );
      await texture.detach(restore: true);
      expect(mpv.outputWrites, ['wid=42', 'wid=99']);
      expect(replacements, 0);
      expect(lost, 0);
      expectRestored();
    },
  );

  test('SDR output never allocates a second texture', () async {
    final sdr = _Output(
      original.player,
      const VideoControllerConfiguration(vo: 'gpu-next', ohosHdrMode: 'no'),
    );
    addTearDown(sdr.dispose);
    video.notifier.value = sdr;
    await expectLater(attach(), throwsStateError);
    expect(video.notifier.value, same(sdr));
    expect(calls, isEmpty);
    expect(mpv.writes, isEmpty);
  });

  test('native allocation failure leaves the HDR output intact', () async {
    result = null;
    await expectLater(attach(), throwsStateError);
    expect(video.notifier.value, same(original));
    expect(calls.map((call) => call.method), [_create, _dispose]);
    expect(mpv.writes, isEmpty);
  });

  test('missing video dimensions prevent texture allocation', () async {
    original.rect.value = null;
    await expectLater(attach(), throwsStateError);
    expect(video.notifier.value, same(original));
    expect(calls, isEmpty);
    expect(mpv.writes, isEmpty);
  });

  test(
    'PiP reactivates a disabled output before the main view mounts',
    () async {
      original.wid.value = null;
      mpv.options['vo'] = 'null';
      mpv.options['wid'] = '0';
      final texture = await attach();
      expect(video.notifier.value, same(original));
      expect(original.wid.value, isNull);
      expect(mpv.outputWrites, ['wid=42', 'vo=gpu-next']);
      expect(mpv.options['wid'], '42');
      expect(mpv.options['vo'], 'gpu-next');
      expect(texture.failed, isFalse);
      expect(lost, 0);
      await texture.detach(restore: true);
      expect(voAtDispose, 'null');
      expect(mpv.options['ohos-hdr-mode'], 'auto');
      expect(original.wid.value, isNull);
    },
  );

  test('unreadable HDR settings cancel the switch before any write', () async {
    mpv.options['target-prim'] = '';
    await expectLater(attach(), throwsStateError);
    expect(video.notifier.value, same(original));
    expect(calls.map((call) => call.method), [_create, _resize, _dispose]);
    expect(mpv.writes, isEmpty);
  });

  test('a silently rejected surface binding rolls back SDR settings', () async {
    mpv.rejectedWid = '42';
    await expectLater(attach(), throwsStateError);
    expectRestored();
  });

  test('abandoning the source does not remount the old HDR view', () async {
    final texture = await attach();
    await texture.detach(restore: false);
    expect(video.notifier.value, same(original));
    expect(voAtDispose, 'null');
    expect(calls.map((call) => call.method), [_create, _resize, _dispose]);
  });

  test(
    'recreated main surface is parked until the updated wid is restored',
    () async {
      final texture = await attach();
      // 模拟系统换色，鸿蒙插件先重绑 XComponent，再公布新 wid。
      mpv.options['wid'] = '100';
      original.wid.value = 100;
      await flushChanges();
      expect(original.wid.value, 100);
      expect(mpv.options['wid'], '42');
      expect(mpv.outputWrites, ['wid=42', 'wid=42']);
      expect(texture.failed, isFalse);
      expect(lost, 0);
      await texture.detach(restore: true);
      expect(mpv.outputWrites, ['wid=42', 'wid=42', 'wid=100']);
      expectRestored(wid: 100);
      original.wid.value = 101;
      await flushChanges();
      expect(mpv.options['wid'], '100');
    },
  );

  test('a pending surface change cannot reclaim output after detach', () async {
    final texture = await attach();
    mpv.options['wid'] = '100';
    original.wid.value = 100;
    await texture.detach(restore: true);
    await flushChanges();
    expect(mpv.outputWrites, ['wid=42']);
    expectRestored(wid: 100);
    expect(lost, 0);
  });

  test('a destroyed main surface is never reused on return', () async {
    final texture = await attach();
    // 模拟原生 Surface 销毁时插件关闭输出，纹理仍存活。
    original.wid.value = null;
    mpv.options['vo'] = 'null';
    await flushChanges();
    expect(texture.failed, isFalse);
    expect(lost, 0);
    expect(mpv.outputWrites, ['wid=42', 'vo=gpu-next']);
    await texture.detach(restore: true);
    expect(voAtDispose, 'null');
    expect(mpv.options['ohos-hdr-mode'], 'auto');
    expect(calls.last.method, _dispose);
    expect(video.notifier.value, same(original));
    expect(original.wid.value, isNull);
    expect(texture.hasMainSurface, isFalse);
    await texture.waitForMainView(shouldWait: () => false);
    var waits = 0;
    await texture.waitForMainView(
      shouldWait: () {
        if (++waits == 1) original.wid.value = 101;
        return true;
      },
    );
    expect(waits, 1);
    expect(texture.hasMainSurface, isTrue);
  });

  test('the texture follows source geometry only while mounted', () async {
    final texture = await attach();
    const portrait = Rect.fromLTWH(0, 0, 1080, 1920);
    original.rect.value = portrait;
    await flushChanges();
    expect(calls.last.arguments, {
      'handle': '123',
      'width': '1080',
      'height': '1920',
    });
    expect(mpv.outputWrites, ['wid=42']);
    await texture.detach(restore: true);
    original.rect.value = _size;
    await flushChanges();
    expect(calls.map((call) => call.method), [
      _create,
      _resize,
      _resize,
      _dispose,
    ]);
  });

  test('losing the temporary output notifies the fallback path once', () async {
    final texture = await attach();
    mpv.rejectedWid = '42';
    mpv.options['wid'] = '100';
    original.wid.value = 100;
    await flushChanges();
    expect(texture.failed, isTrue);
    expect(lost, 1);
    original.wid.value = 101;
    await flushChanges();
    expect(lost, 1);
    await texture.detach(restore: false);
    expect(calls.last.method, _dispose);
  });

  test(
    'a failed return still releases the texture before rebuilding',
    () async {
      final texture = await attach();
      mpv.rejectedWid = '99';
      await expectLater(texture.detach(restore: true), throwsStateError);
      expect(calls.last.method, _dispose);
      expect(voAtDispose, 'null');
      expect(video.notifier.value, same(original));
    },
  );
}
