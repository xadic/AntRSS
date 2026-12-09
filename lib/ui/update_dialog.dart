import 'package:flutter/material.dart';

import '../app_info.dart';
import '../services/update_service.dart';
import 'widgets/common.dart';

/// 新版本提示。用户选择「立即更新」时用系统浏览器打开更新清单里的下载地址；
/// 选择「稍后」会回调 [onLater]，调用方据此记住被跳过的版本。
Future<void> showUpdateDialog(
  BuildContext context,
  UpdateCheckResult result, {
  VoidCallback? onLater,
}) async {
  final info = result.info;
  if (info == null) return;
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final notes = info.noteLines;

  final action = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
      title: Row(
        children: [
          const AppLogo(size: 26),
          const SizedBox(width: 10),
          Expanded(child: Text('发现新版本 ${info.version}')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '当前版本 $appVersion',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (notes.isEmpty)
              Text(
                '本次更新没有提供说明。',
                style: theme.textTheme.bodySmall,
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final line in notes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '• $line',
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 1.6,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (info.url.isEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '更新清单里没有下载地址，请手动获取新版本。',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop('later'),
          child: const Text('稍后'),
        ),
        if (info.url.isNotEmpty)
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('update'),
            child: const Text('立即更新'),
          ),
      ],
    ),
  );

  if (action == 'later') onLater?.call();
  if (action == 'update') {
    await openExternal(info.url);
  }
}
