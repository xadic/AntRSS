import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/store.dart';
import '../utils/utils.dart';
import 'dialogs.dart';
import 'reader_view.dart';
import 'widgets/common.dart';

/// 订阅源管理页。
class FeedsView extends StatefulWidget {
  const FeedsView({super.key, required this.onOpenFeed});

  final ValueChanged<FeedSource> onOpenFeed;

  @override
  State<FeedsView> createState() => _FeedsViewState();
}

class _FeedsViewState extends State<FeedsView> {
  final store = AppStore.instance;

  Future<void> _refreshAll() async {
    await store.refreshAll();
    if (!mounted) return;
    showToast(context, '刷新完成');
  }

  Future<void> _add() async {
    await showAddSourceDialog(
      context,
      onOpenDoc: (doc) {
        if (mounted) {
          Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => ReaderPage(doc: doc)));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final feeds = store.feeds;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('订阅源'),
        actions: [
          TipIconButton(
            icon: Icons.refresh_rounded,
            tooltip: '刷新全部',
            onPressed: store.isBulkRefreshing ? null : _refreshAll,
          ),
          TipIconButton(
            icon: Icons.add_rounded,
            tooltip: '添加订阅',
            onPressed: _add,
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: feeds.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('添加订阅'),
            ),
      body: feeds.isEmpty
          ? EmptyState(
              icon: Icons.rss_feed_rounded,
              title: '还没有订阅源',
              description:
                  '粘贴 RSS 地址、博客主页，或直接导入微信公众号文章链接。\nWeb 端需要先在设置中配置 CORS 代理。',
              action: FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('添加第一个订阅'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
                  child: Text(
                    '共 ${feeds.length} 个订阅源 · ${store.articles.length} 篇文章 · '
                    '${store.unreadCount} 篇未读',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final feed in feeds) _buildFeedCard(feed),
              ],
            ),
    );
  }

  Widget _buildFeedCard(FeedSource feed) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final unread = store.unreadCountOf(feed.id);
    final total = store.articleCountOf(feed.id);
    final refreshing = store.isFeedRefreshing(feed.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => widget.onOpenFeed(feed),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              SourceAvatar(name: feed.title, imageUrl: feed.iconUrl, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            feed.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (refreshing) ...[
                          const SizedBox(width: 8),
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.8),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        hostLabel(feed.url),
                        '$total 篇',
                        if (feed.lastFetchedAt != null)
                          '更新于 ${formatRelative(feed.lastFetchedAt)}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (feed.lastError != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 12,
                            color: scheme.error,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              feed.lastError!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              CountBadge(count: unread),
              _buildMenu(feed),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMenu(FeedSource feed) {
    return PopupMenuButton<String>(
      tooltip: '更多操作',
      icon: const Icon(Icons.more_vert_rounded, size: 18),
      onSelected: (value) async {
        switch (value) {
          case 'open':
            widget.onOpenFeed(feed);
          case 'refresh':
            final error = await store.refreshFeed(feed);
            if (!mounted) return;
            showToast(context, error ?? '「${feed.title}」已刷新');
          case 'rename':
            await showRenameFeedDialog(context, feed);
          case 'copy':
            await copyText(context, feed.url, hint: '订阅地址已复制');
          case 'read':
            store.markAllRead(feedId: feed.id);
          case 'delete':
            final ok = await showConfirmDialog(
              context,
              title: '删除订阅源',
              message:
                  '将删除「${feed.title}」及其下的 ${store.articleCountOf(feed.id)} 篇文章，收藏内容不受影响。',
            );
            if (!ok) return;
            store.removeFeed(feed.id);
            if (mounted) showToast(context, '已删除「${feed.title}」');
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'open', child: Text('查看文章')),
        PopupMenuItem(value: 'refresh', child: Text('立即刷新')),
        PopupMenuItem(value: 'read', child: Text('全部标记为已读')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'rename', child: Text('重命名')),
        PopupMenuItem(value: 'copy', child: Text('复制订阅地址')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'delete', child: Text('删除订阅源')),
      ],
    );
  }
}
