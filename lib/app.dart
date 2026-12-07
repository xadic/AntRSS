import 'package:flutter/material.dart';

import 'services/store.dart';
import 'theme/app_theme.dart';
import 'ui/home_shell.dart';

/// 应用根组件。
class AntRssApp extends StatelessWidget {
  const AntRssApp({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final mode = switch (store.settings.themeMode) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
        return MaterialApp(
          title: 'AntRSS',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: mode,
          home: const HomeShell(),
          builder: (context, child) {
            // 限制系统字体缩放，避免布局溢出
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale.clamp(0.85, 1.35)),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
        );
      },
    );
  }
}
