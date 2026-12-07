import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/store.dart';
import 'app_filter.dart';
import 'widgets/article_tile.dart';
import 'widgets/common.dart';

/// 文章列表面板（左/中栏）。
class ArticlesPane extends StatefulWidget {
  const ArticlesPane({
    super.key,
    required this.articles,
    required this.title,
    required this.filter,
    required this.onFilterChanged,
    required this.onOpen,
    required this.onRefreshAll,
    required this.onAddSource,
    this.selectedId,
    this.showFilterChips = false,
    this.subtitle = '',
  });

  final List<Article> articles;
  final String title;
  final String subtitle;
  final AppFilter filter;
  final ValueChanged<AppFilter> onFilterChanged;
  final ValueChanged<Article> onOpen;
  final VoidCallback onRefreshAll;
  final VoidCallback onAddSource;
  final String? selectedId;
  final bool showFilterChips;

  @override
  State<ArticlesPane> createState() => _ArticlesPaneState();
}

class _ArticlesPaneState extends State<ArticlesPane> {
  final TextEditingController _searchController = TextEditingController();
  bool _searching = false;
  String _keyword = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Article> get _visible {
    if (_keyword.trim().isEmpty) return widget.articles;
    final lower = _keyword.trim().toLowerCase();
    return widget.articles.where((article) {
      return article.title.toLowerCase().contains(lower) ||
          article.summary.toLowerCase().contains(lower) ||
          article.sourceName.toLowerCase().contains(lower);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final store = AppStore.instance;
    final list = _visible;

    return Column(
      children: [
        Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              if (_searching) ...[
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    autofocus: true,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: '搜索标题、摘要或来源',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                    ),
                    onChanged: (value) => setState(() => _keyword = value),
                  ),
                ),
                TipIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭搜索',
                  onPressed: () => setState(() {
                    _searching = false;
                    _keyword = '';
                    _searchController.clear();
                  }),
                ),
              ] else ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (widget.subtitle.isNotEmpty)
                        Text(
                          widget.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                    ],
                  ),
                ),
                TipIconButton(
                  icon: Icons.search_rounded,
                  tooltip: '搜索',
                  onPressed: () => setState(() => _searching = true),
                ),
                TipIconButton(
                  icon: Icons.add_rounded,
                  tooltip: '添加订阅 / 链接',
                  onPressed: widget.onAddSource,
                ),
                TipIconButton(
                  icon: Icons.done_all_rounded,
                  tooltip: '全部标记为已读',
                  onPressed: () {
                    store.markAllRead(feedId: widget.filter.feedId);
                    showToast(context, '已全部标记为已读');
                  },
                ),
                TipIconButton(
                  icon: store.isBulkRefreshing
                      ? Icons.sync_rounded
                      : Icons.refresh_rounded,
                  tooltip: '刷新全部订阅',
                  onPressed: store.isBulkRefreshing
                      ? null
                      : () {
                          widget.onRefreshAll();
                        },
                ),
              ],
            ],
          ),
        ),
        if (widget.showFilterChips)
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _chip(
                  '全部',
                  widget.filter.isAll,
                  () => widget.onFilterChanged(const AppFilter.all()),
                ),
                _chip(
                  '未读',
                  widget.filter.isUnread,
                  () => widget.onFilterChanged(const AppFilter.unread()),
                ),
                _chip(
                  '星标',
                  widget.filter.isStarred,
                  () => widget.onFilterChanged(const AppFilter.starred()),
                ),
              ],
            ),
          ),
        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.4)),
        Expanded(
          child: list.isEmpty
              ? EmptyState(
                  icon: _keyword.isEmpty
                      ? Icons.article_outlined
                      : Icons.search_off_rounded,
                  title: _keyword.isEmpty ? '这里还没有文章' : '没有匹配的文章',
                  description: _keyword.isEmpty
                      ? '添加订阅源后，刷新即可看到最新内容；\n也可以直接粘贴微信文章链接开始阅读。'
                      : '换个关键词试试',
                  action: _keyword.isEmpty
                      ? FilledButton.icon(
                          onPressed: widget.onAddSource,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('添加订阅'),
                        )
                      : null,
                )
              : ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: list.length,
                  itemBuilder: (context, index) {
                    final article = list[index];
                    return ArticleTile(
                      key: ValueKey(article.id),
                      article: article,
                      selected: article.id == widget.selectedId,
                      bookmarked: store.isBookmarked(article.link),
                      onTap: () => widget.onOpen(article),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
