import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/app_theme.dart';
import '../../utils/utils.dart';
import 'common.dart';

/// 文章列表项。
class ArticleTile extends StatelessWidget {
  const ArticleTile({
    super.key,
    required this.article,
    required this.onTap,
    this.selected = false,
    this.bookmarked = false,
  });

  final Article article;
  final VoidCallback onTap;
  final bool selected;
  final bool bookmarked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final unread = !article.isRead;
    final time = formatRelative(article.publishedAt ?? article.fetchedAt);
    final thumbnail = article.imageUrl;

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          border: Border(
            left: BorderSide(
              width: 3,
              color: selected ? scheme.primary : Colors.transparent,
            ),
            bottom: BorderSide(
              width: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.28),
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(13, 13, 14, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 7, right: 9),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: unread
                      ? scheme.primary
                      : scheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    article.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                      height: 1.35,
                      color: unread
                          ? scheme.onSurface
                          : scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                  if (article.summary.trim().isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      collapseText(article.summary, maxLength: 140),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            if (article.isWechat) ...[
                              const WechatTag(compact: true),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                article.sourceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: AppTheme.colorFor(article.sourceName),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '· $time',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.8,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (article.isStarred)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.star_rounded,
                            size: 15,
                            color: Colors.amber.shade600,
                          ),
                        ),
                      if (bookmarked)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            Icons.bookmark_rounded,
                            size: 14,
                            color: scheme.primary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (thumbnail != null && thumbnail.isNotEmpty) ...[
              const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  thumbnail,
                  width: 68,
                  height: 68,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
