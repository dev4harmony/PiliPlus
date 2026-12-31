import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool, RxInt;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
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
        onRequest: (options, handler) {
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
                        'baseUrl': 'https://example.invalid/video',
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

  test('a stale source cannot change the active video orientation', () async {
    final player = PlPlayerController.getInstance()..isVertical = true;
    await player.setDataSource(
      NetworkSource(
        videoSource: 'https://example.invalid/video',
        audioSource: null,
      ),
      isSourceCurrent: () => false,
      isVertical: false,
      autoFullScreenFlag: true,
    );
    expect(player.isVertical, isTrue);
    expect(player.isFullScreen.value, isFalse);
    expect(player.videoPlayerController, isNull);
  });
}
