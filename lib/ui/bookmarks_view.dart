import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/store.dart';
import '../utils/utils.dart';
import 'dialogs.dart';
import 'widgets/common.dart';

/// 收藏页：按分类管理收藏的链接。
class BookmarksView extends StatefulWidget {
  const BookmarksView({super.key, required this.onOpen});

  final ValueChanged<ReaderDoc> onOpen;

  @override
  State<BookmarksView> createState() => _BookmarksViewState();
}

class _BookmarksViewState extends State<BookmarksView> {
  final store = AppStore.instance;
  String? _categoryId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final list = store.bookmarksIn(_categoryId);

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('收藏'),
        actions: [
          TipIconButton(
            icon: Icons.tune_rounded,
            tooltip: '管理分类',
            onPressed: () async {
              await showCategoryManager(context);
              if (mounted) setState(() {});
            },
          ),
          TipIconButton(
            icon: Icons.add_link_rounded,
            tooltip: '添加链接收藏',
            onPressed: () =>
                showAddSourceDialog(context, onOpenDoc: widget.onOpen),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _chip(
                  context,
                  label: '全部',
                  count: store.bookmarks.length,
                  color: scheme.primary,
                  selected: _categoryId == null,
                  onTap: () => setState(() => _categoryId = null),
                ),
                for (final category in store.categories)
                  _chip(
                    context,
                    label: category.name,
                    count: store.bookmarkCountOf(category.id),
                    color: Color(category.color),
                    selected: _categoryId == category.id,
                    onTap: () => setState(() => _categoryId = category.id),
                  ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          Expanded(
            child: list.isEmpty
                ? EmptyState(
                    icon: Icons.bookmark_border_rounded,
                    title: _categoryId == null ? '还没有收藏' : '该分类下还没有内容',
                    description: '阅读文章时点击右上角书签图标即可收藏，\n并选择归入的分类。',
                    action: FilledButton.icon(
                      onPressed: () => showAddSourceDialog(
                        context,
                        onOpenDoc: widget.onOpen,
                      ),
                      icon: const Icon(Icons.add_link_rounded, size: 18),
                      label: const Text('收藏一个链接'),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                    itemCount: list.length,
                    itemBuilder: (context, index) =>
                        _buildTile(context, list[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chip(
    BuildContext context, {
    required String label,
    required int count,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.14)
                : theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.4,
                  ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? color.withValues(alpha: 0.5)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? color : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '$count',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.8,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTile(BuildContext context, Bookmark bookmark) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final category = store.categoryById(bookmark.categoryId);
    final categoryColor = category == null
        ? scheme.primary
        : Color(category.color);
    final thumbnail = bookmark.imageUrl;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => widget.onOpen(bookmark.toDoc()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 6, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bookmark.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: categoryColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            category?.name ?? '未分类',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: categoryColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (bookmark.isWechat) ...[
                          const WechatTag(compact: true),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            [
                              if (bookmark.sourceName.isNotEmpty)
                                bookmark.sourceName,
                              formatRelative(bookmark.savedAt),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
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
                    width: 58,
                    height: 58,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ],
              PopupMenuButton<String>(
                tooltip: '更多',
                icon: const Icon(Icons.more_vert_rounded, size: 18),
                onSelected: (value) async {
                  switch (value) {
                    case 'move':
                      final id = await showCategoryPicker(
                        context,
                        categories: store.categories,
                        currentId: bookmark.categoryId,
                        title: '移动到分类',
                      );
                      if (id == null) return;
                      store.setBookmarkCategory(bookmark.url, id);
                      if (mounted) setState(() {});
                    case 'open':
                      await openExternal(bookmark.url);
                    case 'copy':
                      await copyText(context, bookmark.url, hint: '链接已复制');
                    case 'delete':
                      final ok = await showConfirmDialog(
                        context,
                        title: '删除收藏',
                        message: '确定要删除收藏「${bookmark.title}」吗？',
                      );
                      if (!ok) return;
                      store.deleteBookmark(bookmark.url);
                      if (mounted) setState(() {});
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'move', child: Text('移动到分类')),
                  const PopupMenuItem(value: 'open', child: Text('用浏览器打开')),
                  const PopupMenuItem(value: 'copy', child: Text('复制链接')),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('删除收藏', style: TextStyle(color: scheme.error)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
