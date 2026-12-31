import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, GetNavigation, Rx, RxBool, RxInt;
import 'package:hive_ce/hive.dart';

class _VideoPage extends VideoDetailController {
  int starts = 0;

  @override
  Future<void> playerInit({
    bool? autoplay,
    bool autoFullScreenFlag = false,
  }) async {
    starts++;
  }
}

// 保留真实页面的 playerInit，在原生播放器队列入口截取有效性检查。
class _QueueProbe extends Fake implements PlPlayerController {
  @override
  Object? sourceOwner;
  @override
  int? cid;
  @override
  final dataStatus = Rx(DataStatus.loaded);
  @override
  bool processing = false;
  @override
  bool playerDisposed = false;

  late bool Function() isCurrent;
  bool? direction;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #setDataSource) {
      return super.noSuchMethod(invocation);
    }
    final args = invocation.namedArguments;
    isCurrent = args[#isSourceCurrent] as bool Function();
    direction = args[#isVertical] as bool?;
    return Future<void>.value();
  }
}

class _QueuedPage extends VideoDetailController {
  final _probe = _QueueProbe();

  @override
  _QueueProbe get plPlayerController => _probe;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final oldRequest = Completer<void>();
  final releaseOld = Completer<void>();
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('piliplus-player-test-');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('setting');
    await GStorage.setting.put(SettingBoxKey.buvid, 'test-buvid');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'test-key',
    });
    Request();
    Request.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.queryParameters['cid'] == 3) {
            oldRequest.complete();
            await releaseOld.future;
          }
          if (options.queryParameters['cid'] == 2) {
            handler.resolve(
              Response(requestOptions: options, data: {'code': -404}),
            );
            return;
          }
          final data = options.path == Api.ugcUrl
              ? {
                  'support_formats': [
                    {
                      'quality': 80,
                      'codecs': ['avc1'],
                    },
                  ],
                  'dash': {
                    'video': [
                      {
                        'id': 80,
                        'codecs': 'avc1',
                        'width': 720,
                        'height': 1280,
                        'baseUrl': options.queryParameters['cid'] == 3
                            ? 'https://example.invalid/old'
                            : 'https://example.invalid/video',
                      },
                    ],
                  },
                }
              : {'b_3': 'test-b3', 'b_4': 'test-b4'};
          handler.resolve(
            Response(
              requestOptions: options,
              data: {'code': 0, 'data': data},
            ),
          );
        },
      ),
    );
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'overlay can check completion and handle taps before player creation',
    () async {
      final controller = PlPlayerController.getInstance();
      expect(controller.videoPlayerController, isNull);
      expect(controller.isCompleted, isFalse);
      await controller.onDoubleTapCenter();
      await controller.play();
      expect(controller.playerStatus.isPlaying, isFalse);
    },
  );

  _VideoPage createPage(int cid) {
    return _VideoPage()
      ..heroTag = 'A'
      ..isFileSource = false
      ..videoType = .ugc
      ..bvid = 'BV1test'
      ..cid = RxInt(cid)
      ..isVertical = RxBool(false)
      ..ratio = 16 / 9
      ..autoPlay = true;
  }

  void show(String tag) {
    PlPlayerController.setPlayCallBack(
      null,
      playOwner: (tag: tag, type: null),
    );
  }

  test('late play URLs cannot start a covered page until it returns', () async {
    final page = createPage(1);
    final player = page.plPlayerController
      ..cacheVideoQa = 80
      ..isVertical = false;
    addTearDown(() => PlPlayerController.setPlayCallBack(null));
    show('A');
    final pending = page.queryVideoUrl(
      fromReset: true,
      autoFullScreenFlag: true,
    );
    show('B');
    await pending;
    expect(page.videoUrl, 'https://example.invalid/video');
    expect(page.isVertical.value, isTrue);
    expect(player.isVertical, isFalse);
    expect(page.starts, 0);
    page.isShowing = false;
    show('A');
    expect(page.initPlayerIfNeeded(true), isNull);
    expect(page.starts, 0);
    page.isShowing = true;
    await page.initPlayerIfNeeded(false);
    expect(page.starts, 1);
  });

  test('a covered page failing to load cannot exit fullscreen', () async {
    final page = createPage(2);
    final player = page.plPlayerController;
    addTearDown(() {
      player.isFullScreen.value = false;
      PlPlayerController.setPlayCallBack(null);
    });
    show('A');
    final pending = page.queryVideoUrl();
    show('B');
    player.isFullScreen.value = true;
    await pending;
    expect(page.autoPlay, isFalse);
    expect(player.isFullScreen.value, isTrue);
    expect(page.starts, 0);
  });

  test(
    'system controls can change episodes behind a non-player route',
    () async {
      final page = createPage(1)..isShowing = false;
      final player = page.plPlayerController
        ..sourceOwner = page
        ..cacheVideoQa = 80
        ..isVertical = false;
      addTearDown(() {
        player.sourceOwner = null;
        PlPlayerController.setPlayCallBack(null);
      });
      show('A');
      await page.queryVideoUrl(fromReset: true);
      expect(page.starts, 1);
      expect(page.isVertical.value, isTrue);
      expect(player.isVertical, isFalse);
      expect(page.initPlayerIfNeeded(true), isNull);

      // 本地分集也走 initPlayerIfNeeded，但不经过网络请求。
      page.isFileSource = true;
      await page.initPlayerIfNeeded(false);
      expect(page.starts, 2);
      show('B');
      expect(page.initPlayerIfNeeded(false), isNull);
      show('A');
      player.sourceOwner = Object();
      expect(page.initPlayerIfNeeded(false), isNull);
    },
  );

  test('late disposal cannot unregister the restored page', () {
    addTearDown(() => PlPlayerController.setPlayCallBack(null));
    show('A');
    show('B');
    show('A');
    PlPlayerController.clearPlayCallBack('B');
    expect(PlPlayerController.playOwner?.tag, 'A');
    PlPlayerController.clearPlayCallBack('A');
    expect(PlPlayerController.playOwner, isNull);
  });

  test('an old live room cannot open a stream over the current video', () {
    final previous = Get.routing.args;
    addTearDown(() {
      Get.routing.args = previous;
      PlPlayerController.setPlayCallBack(null);
    });
    Get.routing.args = 123;
    final room = LiveRoomController('live')
      ..videoUrl = 'https://example.invalid/stream';
    show('live');
    expect(room.isCurrentRoom, isTrue);
    room.isShowing = false;
    expect(room.playerInit(autoFullScreenFlag: true), isNull);
    room.isShowing = true;
    show('A');
    expect(room.isCurrentRoom, isFalse);
    expect(room.playerInit(autoFullScreenFlag: true), isNull);
    expect(room.plPlayerController.sourceOwner, isNull);
  });

  test('returning to A cannot reactivate its old fullscreen request', () async {
    addTearDown(() => PlPlayerController.setPlayCallBack(null));
    show('A');
    final page = _QueuedPage()
      ..heroTag = 'A'
      ..isFileSource = false
      ..videoType = .ugc
      ..aid = 1
      ..bvid = 'BV1test'
      ..cid = RxInt(1)
      ..isVertical = RxBool(true)
      ..defaultST = const Duration(seconds: 1)
      ..videoUrl = 'https://example.invalid/video'
      ..data = PlayUrlModel()
      ..firstVideo = VideoItem(id: 80, quality: VideoQuality.fromCode(80));
    final player = page.plPlayerController;
    await page.playerInit(autoFullScreenFlag: true);
    final first = player.isCurrent;
    expect(first(), isTrue);
    expect(player.direction, isTrue);
    expect(player.sourceOwner, isNull);
    page.isShowing = false;
    show('B');
    expect(first(), isFalse);
    page.isShowing = true;
    show('A');
    await page.playerInit(autoplay: false);
    expect(first(), isFalse);
    expect(player.isCurrent(), isTrue);

    player.sourceOwner = page;
    page.isShowing = false;
    await page.playerInit();
    expect(player.direction, isNull);
    PlPlayerController.clearPlayCallBack('A');
    expect(player.isCurrent(), isFalse);
  });

  test('only reuse a fully initialized player for the current episode', () {
    final page = _QueuedPage()
      ..heroTag = 'A'
      ..cid = RxInt(1);
    final player = page.plPlayerController
      ..cid = 1
      ..sourceOwner = page;
    expect(page.canReusePlayer, isFalse);
    page.videoState.value = true;
    expect(page.canReusePlayer, isTrue);
    player.processing = true;
    expect(page.canReusePlayer, isFalse);
    player.processing = false;
    player.dataStatus.value = .error;
    expect(page.canReusePlayer, isFalse);
    player.dataStatus.value = .loaded;
    player.cid = 2;
    expect(page.canReusePlayer, isFalse);
    player
      ..cid = 1
      ..sourceOwner = Object();
    expect(page.canReusePlayer, isFalse);
  });

  test(
    'a delayed episode cannot replace the new source on the same page',
    () async {
      final page = createPage(3);
      page.plPlayerController.cacheVideoQa = 80;
      show('A');
      addTearDown(() {
        if (!releaseOld.isCompleted) releaseOld.complete();
        PlPlayerController.setPlayCallBack(null);
      });
      final old = page.queryVideoUrl(fromReset: true);
      await oldRequest.future.timeout(const Duration(seconds: 3));
      page.onReset();
      page.cid.value = 1;
      await page.queryVideoUrl(fromReset: true);
      expect(page.videoUrl, 'https://example.invalid/video');
      releaseOld.complete();
      await old;
      expect(page.videoUrl, 'https://example.invalid/video');
      expect(page.starts, 1);
    },
  );

  test('a stale source cannot change the active video orientation', () async {
    final owner = Object();
    final player = PlPlayerController.getInstance()
      ..sourceOwner = owner
      ..isVertical = true;
    addTearDown(() => player.sourceOwner = null);
    await player.setDataSource(
      NetworkSource(
        videoSource: 'https://example.invalid/video',
        audioSource: null,
      ),
      sourceOwner: Object(),
      isSourceCurrent: () => false,
      isVertical: false,
      autoFullScreenFlag: true,
    );
    expect(player.isVertical, isTrue);
    expect(player.sourceOwner, same(owner));
    expect(player.isFullScreen.value, isFalse);
    expect(player.videoPlayerController, isNull);
  });
}
