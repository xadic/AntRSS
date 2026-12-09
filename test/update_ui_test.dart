import 'package:antrss/services/update_service.dart';
import 'package:antrss/ui/settings_view.dart';
import 'package:antrss/ui/update_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('更新对话框展示版本、更新说明与下载入口', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showUpdateDialog(
                  context,
                  const UpdateCheckResult(
                    info: UpdateInfo(
                      version: '1.1.0',
                      notes: '新增 A\n修复 B',
                      url: 'https://antrss.pages.dev/',
                    ),
                    hasUpdate: true,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('发现新版本 1.1.0'), findsOneWidget);
    expect(find.text('• 新增 A'), findsOneWidget);
    expect(find.text('• 修复 B'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);
    expect(find.text('稍后'), findsOneWidget);
  });

  testWidgets('设置页提供版本更新入口与自动检查开关', (tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: SettingsView()));
    await tester.pump();

    expect(find.text('版本更新'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('启动时自动检查更新'), findsOneWidget);
  });
}
