import 'package:antrss/models/models.dart';
import 'package:antrss/ui/reader_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('阅读页注册文本选区并支持点击图片预览', (tester) async {
    final body = List.filled(
      40,
      '<p>这是一段用于验证复制功能的正文内容，拖动即可选中。</p>',
    ).join();
    final html =
        '$body<p><img src="https://example.com/cover.png" '
        'alt="示例图" width="240" height="160"></p>';
    final doc = ReaderDoc(
      id: 'https://example.com/test',
      title: '测试文章',
      url: 'https://example.com/test',
      contentHtml: html,
    );

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ReaderView(doc: doc))),
    );
    await tester.pumpAndSettle();

    // 正文 RichText 需要注册到 SelectionArea 的选区管理器才能复制
    expect(find.byType(SelectionArea), findsWidgets);
    final richTexts = tester.widgetList<RichText>(find.byType(RichText));
    expect(
      richTexts.any((text) => text.selectionRegistrar != null),
      isTrue,
      reason: '正文 RichText 应注册到 SelectionArea 的选区管理器',
    );

    // 正文按块懒构建，图片在长文底部，滚动到可见区域后才会创建并点击
    expect(find.byType(CustomScrollView), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(Image),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final image = find.byType(Image);
    expect(image, findsWidgets);
    await tester.tap(image.first);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('包裹在大 section 里的长文公式按块懒构建，不会一次性全部解析', (tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final paragraphs = <String>[
      for (var i = 0; i < 60; i++)
        '<p>第 $i 段用于验证长文懒加载渲染，避免所有公式一次性构建。'
            '${'内容' * 12}'
            '<span data-formula="x_{$i}"></span></p>',
    ].join();
    final doc = ReaderDoc(
      id: 'https://example.com/long-math',
      title: '长文公式',
      url: 'https://example.com/long-math',
      contentHtml: '<section style="color:#222">$paragraphs</section>',
    );

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ReaderView(doc: doc))),
    );
    await tester.pumpAndSettle();

    final initialMath = find.byType(Math).evaluate().length;
    expect(initialMath, greaterThan(0));
    expect(initialMath, lessThan(40), reason: '只应构建视口附近的公式');

    await tester.scrollUntilVisible(
      find.textContaining('第 59 段', findRichText: true),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(Math).evaluate().length, lessThan(40));
  });
}
