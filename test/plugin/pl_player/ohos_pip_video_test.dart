import 'package:PiliPlus/plugin/pl_player/widgets/ohos_pip_video.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final playerKey = GlobalKey();
  const videoKey = ValueKey('main-video');
  late ValueNotifier<Rect?> rect;
  setUp(() => rect = ValueNotifier(const Rect.fromLTWH(0, 0, 1920, 1080)));
  tearDown(() => rect.dispose());

  Widget page({bool pip = false, int? texture, double? ratio}) {
    final player = KeyedSubtree(
      key: playerKey,
      child: SizedBox(
        width: 320,
        height: 180,
        child: OhosPipVideo(
          textureId: texture,
          rect: rect,
          fit: BoxFit.contain,
          alignment: Alignment.center,
          aspectRatio: ratio,
          fill: const Color(0xFF000000),
          child: StatefulBuilder(
            key: videoKey,
            builder: (_, _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: pip
            ? player
            : Column(mainAxisSize: MainAxisSize.min, children: [player]),
      ),
    );
  }

  testWidgets('moving into PiP and back keeps the same main video State', (
    tester,
  ) async {
    await tester.pumpWidget(page());
    final main = tester.state(find.byKey(videoKey));
    for (final id in [19, 27]) {
      // 窗口状态和纹理创建分别到达，任意一项都不应拆除原生视图。
      await tester.pumpWidget(page(pip: true));
      expect(tester.state(find.byKey(videoKey)), same(main));
      await tester.pumpWidget(page(pip: true, texture: id));
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, id);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);
      expect(tester.state(find.byKey(videoKey)), same(main));
      await tester.pumpWidget(page(texture: id));
      await tester.pumpWidget(page());
      expect(find.byType(Texture), findsNothing);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
      expect(tester.state(find.byKey(videoKey)), same(main));
    }
  });

  testWidgets('the overlay tracks video geometry and manual aspect ratio', (
    tester,
  ) async {
    await tester.pumpWidget(page(pip: true, texture: 19));
    final texture = find.byType(Texture);
    expect(tester.getRect(texture).size, const Size(320, 180));
    rect.value = const Rect.fromLTWH(0, 0, 1080, 1920);
    await tester.pump();
    expect(tester.getRect(texture).width, closeTo(101.25, 0.01));
    expect(tester.getCenter(texture), tester.getCenter(find.byKey(videoKey)));
    await tester.pumpWidget(page(pip: true, texture: 19, ratio: 4 / 3));
    expect(tester.getRect(texture).size, const Size(240, 180));
  });
}
