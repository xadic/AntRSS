import 'package:antrss/models/models.dart';
import 'package:antrss/ui/reader_view.dart';
import 'package:flutter/material.dart';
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

    // 图片在长文底部，先滚动到可见区域再点击
    final image = find.byType(Image);
    expect(image, findsWidgets);
    await tester.ensureVisible(image.first);
    await tester.pumpAndSettle();
    await tester.tap(image.first);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });
}
