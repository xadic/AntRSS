import 'package:antrss/ui/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('添加订阅对话框在键盘弹出时不溢出且操作按钮可见', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    showAddSourceDialog(context, onOpenDoc: (_) {}),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 键盘遮挡 280，可用区域顶部到底部 360
    expect(find.text('添加订阅 / 链接'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '添加'), findsOneWidget);

    final cancel = tester.getRect(find.widgetWithText(TextButton, '取消'));
    final confirm = tester.getRect(find.widgetWithText(FilledButton, '添加'));
    expect(cancel.top, greaterThanOrEqualTo(0));
    expect(cancel.bottom, lessThanOrEqualTo(360));
    expect(confirm.bottom, lessThanOrEqualTo(360));
  });
}
