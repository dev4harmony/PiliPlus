import 'dart:async';
import 'dart:ui' show Size;

import 'package:PiliPlus/harmony_adapt/device/horizontal_layout_mode.dart';
import 'package:PiliPlus/harmony_adapt/orientation/harmony_orientation.dart';
import 'package:PiliPlus/harmony_adapt/orientation/orientation_policy.dart';
import 'package:PiliPlus/harmony_adapt/window/window_facts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<HarmonyOrientationPolicy> applied;
  late int autoRotateReads;
  late bool autoRotateValue;
  late Size windowSize;
  late HorizontalLayoutMode layoutMode;

  void configure({
    bool portraitForm = false,
    bool portraitPlayerForm = false,
    bool autoRotate = true,
    Size size = const Size(1600, 2560),
    HorizontalLayoutMode mode = HorizontalLayoutMode.adaptive,
    bool isWindowMode = false,
    bool isFreeWindowMode = false,
    Future<bool?> Function()? autoRotateReader,
  }) {
    applied = <HarmonyOrientationPolicy>[];
    autoRotateReads = 0;
    autoRotateValue = autoRotate;
    windowSize = size;
    layoutMode = mode;
    WindowFacts.isWindowMode = isWindowMode;
    WindowFacts.isFreeWindowMode = isFreeWindowMode;

    OrientationPolicy.debugConfigureForTest(
      portraitForm: portraitForm,
      portraitPlayerForm: portraitPlayerForm,
      autoRotateEnabled: autoRotate,
      horizontalLayoutMode: () => layoutMode,
      windowPhysicalSize: () => windowSize,
      autoRotateReader:
          autoRotateReader ??
          () async {
            autoRotateReads += 1;
            return autoRotateValue;
          },
      applyPolicy: (policy) async {
        applied.add(policy);
      },
    );
  }

  tearDown(() {
    OrientationPolicy.debugReset();
    WindowFacts.isWindowMode = false;
    WindowFacts.isFreeWindowMode = false;
  });

  group('平板竖屏进入横屏视频全屏', () {
    test('系统旋转锁定时：点全屏转横（支持180°翻转），退全屏显式恢复竖屏，离页恢复跟随系统', () async {
      configure(
        autoRotate: false,
        size: const Size(1600, 2560), // 16:10 平板竖屏，比例 1.6
      );

      OrientationPolicy.setPlayerPage(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.keepCurrentOrientation, isTrue);

      // 竖屏点击横屏视频全屏
      await OrientationPolicy.setFullScreen(true);
      expect(autoRotateReads, 1);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);
      expect(applied.last, HarmonyOrientationPolicy.landscapeOnly);
      expect(OrientationPolicy.keepCurrentOrientation, isFalse);
      expect(OrientationPolicy.isTempLandscapeFullScreen, isTrue);

      // 窗口旋转为横屏后落定
      windowSize = const Size(2560, 1600);
      OrientationPolicy.onLandscapeSettled();
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);

      // 退出全屏：旋转锁仍开着，下发 userPortrait 显式恢复竖屏
      await OrientationPolicy.setFullScreen(false);
      expect(autoRotateReads, 2);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);
      expect(applied.last, HarmonyOrientationPolicy.userPortrait);
      expect(OrientationPolicy.isTemporaryPortrait, isTrue);
      expect(OrientationPolicy.isTempLandscapeFullScreen, isFalse);

      // 离开播放页回首页：恢复 followSystem，不残留 userPortrait
      OrientationPolicy.setPlayerPage(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(applied.last, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.isTemporaryPortrait, isFalse);
    });

    test('系统旋转锁定关闭时：点全屏临时转横，横持看完退全屏直接恢复跟随系统（留横屏双栏）', () async {
      configure(
        autoRotate: true,
        size: const Size(1600, 2560),
      );

      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userLandscape);
      expect(OrientationPolicy.keepCurrentOrientation, isFalse);
      expect(OrientationPolicy.isTempLandscapeFullScreen, isTrue);

      // 窗口转横后仍保持 userLandscape，不会因设备尚竖持而被系统拉回竖屏
      windowSize = const Size(2560, 1600);
      final countBeforeSettle = applied.length;
      OrientationPolicy.onLandscapeSettled();
      expect(applied.length, countBeforeSettle);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userLandscape);

      // 退出全屏：旋转锁关闭，直接恢复 followSystem，横持留双栏、竖持随传感器回竖屏
      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(applied.last, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.isTemporaryPortrait, isFalse);
    });

    test('全屏期间动态切换系统旋转锁定：退出全屏按最新锁定状态决定是否回竖屏', () async {
      // 1) 锁开进入 → 途中关锁 → 退全屏恢复 followSystem
      configure(autoRotate: false, size: const Size(1600, 2560));
      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);

      autoRotateValue = true;
      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.isTemporaryPortrait, isFalse);

      // 2) 锁关进入 → 途中开锁 → 退全屏发 userPortrait 回竖屏
      configure(autoRotate: true, size: const Size(1600, 2560));
      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userLandscape);

      autoRotateValue = false;
      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);
      expect(OrientationPolicy.isTemporaryPortrait, isTrue);
    });

    test('平板原本已是横屏时：进出全屏全程保持 followSystem，不读取旋转锁也不回竖屏', () async {
      configure(
        autoRotate: false,
        size: const Size(2560, 1600), // 原本就是横屏
      );

      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(autoRotateReads, 0);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.keepCurrentOrientation, isTrue);
      expect(OrientationPolicy.isTempLandscapeFullScreen, isFalse);

      await OrientationPolicy.setFullScreen(false);
      expect(autoRotateReads, 0);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.isTemporaryPortrait, isFalse);
    });

    test('平板竖屏播放竖屏视频时：不转横，保持 followSystem', () async {
      configure(autoRotate: false, size: const Size(1600, 2560));

      OrientationPolicy.setPlayerPage(true);
      OrientationPolicy.setVideoVertical(true);
      await OrientationPolicy.setFullScreen(true);
      expect(autoRotateReads, 0);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.keepCurrentOrientation, isTrue);
    });

    test('自由多窗与分屏/悬浮窗下：绝不触发旋转，保持 followSystem', () async {
      for (final (winMode, freeMode) in const [(true, false), (false, true)]) {
        configure(
          autoRotate: false,
          size: const Size(1200, 2000),
          isWindowMode: winMode,
          isFreeWindowMode: freeMode,
        );
        OrientationPolicy.setPlayerPage(true);
        await OrientationPolicy.setFullScreen(true);
        expect(autoRotateReads, 0);
        expect(
          OrientationPolicy.current,
          HarmonyOrientationPolicy.followSystem,
        );
        expect(OrientationPolicy.keepCurrentOrientation, isTrue);
      }
    });

    test('临时横屏全屏期间：压入子页返回、切后台回前台、连播切竖屏视频均能正确收口', () async {
      configure(autoRotate: false, size: const Size(1600, 2560));
      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);

      // 压入 UP 主主页：非播放页恢复 followSystem，返回播放页恢复 landscapeOnly
      OrientationPolicy.setPlayerPage(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      OrientationPolicy.setPlayerPage(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);

      // 后台关闭旋转锁后回前台：刷新为 userLandscape
      autoRotateValue = true;
      await OrientationPolicy.onForeground();
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userLandscape);

      // 切回锁开并在全屏途中连播到竖屏视频：不再强锁横屏，但退出全屏仍回竖屏
      autoRotateValue = false;
      await OrientationPolicy.onForeground();
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);
      OrientationPolicy.setVideoVertical(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);

      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);
    });
  });

  group('折叠屏比例分界（沿用 kScreenRatio = 1.2）', () {
    test('方形大折叠内屏与三折叠双屏态（长宽比 < 1.2）：保持 followSystem 不转屏', () async {
      const squareSizes = [
        Size(2224, 2496), // Mate X5 内屏：1.122
        Size(2240, 2440), // Mate X6/X7 内屏：1.089
        Size(2048, 2232), // Mate XT 三折叠双屏态：1.090
      ];
      for (final size in squareSizes) {
        configure(autoRotate: false, size: size);
        OrientationPolicy.setPlayerPage(true);
        await OrientationPolicy.setFullScreen(true);
        expect(
          autoRotateReads,
          0,
          reason: 'size=$size 不应读取旋转锁也不应主动转横',
        );
        expect(
          OrientationPolicy.current,
          HarmonyOrientationPolicy.followSystem,
        );
        expect(OrientationPolicy.keepCurrentOrientation, isTrue);
      }
    });

    test('三折叠三屏态与阔折叠内屏（长宽比 ≥ 1.2）：竖屏进横屏视频全屏自动转横', () async {
      const wideSizes = [
        Size(2232, 3184), // Mate XT 三折叠三屏态：1.427
        Size(1414, 2000), // Pura X Max 阔折叠内屏：1.414
      ];
      for (final size in wideSizes) {
        configure(autoRotate: false, size: size);
        OrientationPolicy.setPlayerPage(true);
        await OrientationPolicy.setFullScreen(true);
        expect(
          OrientationPolicy.current,
          HarmonyOrientationPolicy.landscapeOnly,
          reason: 'size=$size 竖屏点横屏视频全屏应转横',
        );
        expect(OrientationPolicy.keepCurrentOrientation, isFalse);

        await OrientationPolicy.setFullScreen(false);
        expect(
          OrientationPolicy.current,
          HarmonyOrientationPolicy.userPortrait,
        );
      }
    });
  });

  group('横屏适配模式覆盖（forceOn / forceOff）', () {
    test('手机强制启用横屏适配：横持不干预；竖持点全屏转横，锁开回竖、锁关回跟随系统', () async {
      // 1) 横持进入全屏：全程 followSystem
      configure(
        portraitForm: true,
        portraitPlayerForm: true,
        autoRotate: true,
        size: const Size(2400, 1080),
        mode: HorizontalLayoutMode.forceOn,
      );
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(OrientationPolicy.keepCurrentOrientation, isTrue);

      // 2) 竖持 + 锁关：点全屏转横，横持退出恢复 followSystem（留横屏双栏）
      configure(
        portraitForm: true,
        portraitPlayerForm: true,
        autoRotate: true,
        size: const Size(1080, 2400),
        mode: HorizontalLayoutMode.forceOn,
      );
      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userLandscape);
      windowSize = const Size(2400, 1080);
      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);

      // 3) 竖持 + 锁开：点全屏转横，退出显式回竖屏
      configure(
        portraitForm: true,
        portraitPlayerForm: true,
        autoRotate: false,
        size: const Size(1080, 2400),
        mode: HorizontalLayoutMode.forceOn,
      );
      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);
      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);
    });

    test('平板强制禁用横屏适配：非播放页与播放页统一按手机竖屏形态处理，不卡横屏', () async {
      configure(
        portraitForm: false,
        portraitPlayerForm: false,
        autoRotate: true,
        size: const Size(1600, 2560),
        mode: HorizontalLayoutMode.forceOff,
      );

      // 非播放页锁正向竖屏
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.portraitFixed);

      // 播放页横屏视频非全屏发 userPortrait（与手机一致，不会卡横屏）
      OrientationPolicy.setPlayerPage(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);
      expect(OrientationPolicy.keepCurrentOrientation, isFalse);

      // 竖屏视频整页锁正向竖屏
      OrientationPolicy.setVideoVertical(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.portraitFixed);
      OrientationPolicy.setVideoVertical(false);

      // 横屏视频全屏与退出
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userLandscape);
      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);
    });
  });

  group('普通手机回归与异步竞态保护', () {
    test('直板手机现有策略保持不变', () async {
      configure(
        portraitForm: true,
        portraitPlayerForm: true,
        autoRotate: true,
        size: const Size(1080, 2400),
      );
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.portraitFixed);

      OrientationPolicy.setPlayerPage(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);

      // 横屏自动进全屏（锁关）→ systemDecided
      windowSize = const Size(2400, 1080);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.systemDecided);

      // 退出全屏 → userPortrait
      await OrientationPolicy.setFullScreen(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.userPortrait);

      // 竖屏手动进全屏（锁开）→ landscapeOnly
      windowSize = const Size(1080, 2400);
      autoRotateValue = false;
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);
    });

    test('退出全屏异步读旋转锁期间已离开播放页时，不会误置恢复竖屏或覆盖首页策略', () async {
      final exitCompleter = Completer<bool?>();
      var calls = 0;
      configure(
        autoRotate: false,
        size: const Size(1600, 2560),
        autoRotateReader: () {
          calls += 1;
          if (calls == 1) return Future<bool?>.value(false);
          return exitCompleter.future;
        },
      );

      OrientationPolicy.setPlayerPage(true);
      await OrientationPolicy.setFullScreen(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.landscapeOnly);

      final exitFuture = OrientationPolicy.setFullScreen(false);
      // 模拟 onCloseAll 立即 pop 回首页
      OrientationPolicy.setPlayerPage(false);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      final countAfterLeave = applied.length;

      exitCompleter.complete(false);
      await exitFuture;

      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
      expect(applied.length, countAfterLeave);

      // 再次进播放页不应残留上次的 userPortrait
      OrientationPolicy.setPlayerPage(true);
      expect(OrientationPolicy.current, HarmonyOrientationPolicy.followSystem);
    });
  });
}
