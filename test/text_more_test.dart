import 'package:PiliPlus/common/widgets/text_more/text_more.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 100, child: child),
        ),
      ),
    );
  }

  const style = TextStyle(fontSize: 20, height: 1);

  testWidgets('TextMore 溢出时补一行，且「查看更多」可点击', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      wrap(
        TextMore(
          'hello world hello world hello world hello world',
          maxLines: 1,
          style: style,
          primary: const Color(0xFF0000FF),
          onShowMore: () => tapped = true,
        ),
      ),
    );

    final rect = tester.getRect(find.byType(TextMore));
    // 一行文本 + 一行「查看更多」
    expect(rect.height, greaterThan(30));

    await tester.tapAt(Offset(rect.left + 2, rect.bottom - 5));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('TextMore 不传 onShowMore 时也补行', (tester) async {
    await tester.pumpWidget(
      wrap(
        const TextMore(
          'hello world hello world hello world hello world',
          maxLines: 1,
          style: style,
          primary: Color(0xFF0000FF),
        ),
      ),
    );

    expect(tester.getRect(find.byType(TextMore)).height, greaterThan(30));
  });

  testWidgets('TextMore 未溢出时不补行', (tester) async {
    await tester.pumpWidget(
      wrap(
        const TextMore(
          'hi',
          maxLines: 1,
          style: style,
          primary: Color(0xFF0000FF),
        ),
      ),
    );

    expect(tester.getRect(find.byType(TextMore)).height, lessThan(30));
  });

  testWidgets('普通 Text 保持省略行为，不补「查看更多」', (tester) async {
    await tester.pumpWidget(
      wrap(
        const Text(
          'hello world hello world hello world hello world',
          maxLines: 1,
          style: style,
        ),
      ),
    );

    expect(tester.getRect(find.byType(Text)).height, lessThan(30));
  });
}
