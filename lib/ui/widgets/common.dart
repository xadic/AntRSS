import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_theme.dart';

/// 轻提示。
void showToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        duration: const Duration(seconds: 3),
      ),
    );
}

/// 用系统浏览器打开链接。
Future<void> openExternal(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return;
  await launchUrl(uri, mode: LaunchMode.platformDefault);
}

/// 复制文本到剪贴板。
Future<void> copyText(BuildContext context, String text, {String? hint}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showToast(context, hint ?? '已复制到剪贴板');
}

/// 应用标识。
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.seed, AppTheme.accent],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.rss_feed_rounded,
        size: size * 0.6,
        color: Colors.white,
      ),
    );
  }
}

/// 订阅源头像：优先展示站点图标，否则显示首字母。
class SourceAvatar extends StatelessWidget {
  const SourceAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.size = 40,
    this.isWechat = false,
  });

  final String name;
  final String? imageUrl;
  final double size;
  final bool isWechat;

  @override
  Widget build(BuildContext context) {
    final color = isWechat
        ? AppTheme.wechatGreen
        : AppTheme.colorFor(name.isEmpty ? '?' : name);
    final letter = name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        letter,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.42,
        ),
      ),
    );
    final url = imageUrl;
    if (url == null || url.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : fallback,
      ),
    );
  }
}

/// 空状态占位。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.action,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? 24 : 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 34, color: scheme.primary),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (description != null) ...[
              const SizedBox(height: 8),
              Text(
                description!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// 小型图标按钮（带 tooltip）。
class TipIconButton extends StatelessWidget {
  const TipIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.color,
    this.size = 20,
    this.dense = true,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: size,
      visualDensity: dense ? VisualDensity.compact : null,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      color: color,
      icon: Icon(icon),
    );
  }
}

/// 未读数量徽标。
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count, this.highlight = true});

  final int count;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final background = highlight
        ? scheme.primary
        : scheme.onSurface.withValues(alpha: 0.08);
    final foreground = highlight ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      constraints: const BoxConstraints(minWidth: 22),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        count > 999 ? '999+' : '$count',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: foreground,
          height: 1.3,
        ),
      ),
    );
  }
}

/// 微信来源标记。
class WechatTag extends StatelessWidget {
  const WechatTag({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: AppTheme.wechatGreen.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.chat_bubble_rounded,
            size: 10,
            color: AppTheme.wechatGreen,
          ),
          const SizedBox(width: 3),
          Text(
            compact ? '微信' : '微信公众号',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: AppTheme.wechatGreen,
            ),
          ),
        ],
      ),
    );
  }
}
