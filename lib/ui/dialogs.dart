import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../utils/utils.dart';
import 'widgets/common.dart';

/// 推荐订阅源。
const List<(String, String)> recommendedFeeds = [
  ('阮一峰的网络日志', 'https://www.ruanyifeng.com/blog/atom.xml'),
  ('少数派', 'https://sspai.com/feed'),
  ('V2EX 最新', 'https://www.v2ex.com/index.xml'),
  ('Hacker News', 'https://news.ycombinator.com/rss'),
  ('Solidot 奇客', 'https://www.solidot.org/index.rss'),
  ('IT 之家', 'https://www.ithome.com/rss/'),
  ('Rust Blog', 'https://blog.rust-lang.org/feed.xml'),
  ('少数派 Matrix', 'https://sspai.com/feed/matrix'),
];

/// 添加订阅 / 链接对话框。
Future<void> showAddSourceDialog(
  BuildContext context, {
  required ValueChanged<ReaderDoc> onOpenDoc,
  String? category,
}) {
  final store = AppStore.instance;
  final controller = TextEditingController();
  var busy = false;
  String? error;

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        Future<void> submit() async {
          final input = controller.text.trim();
          if (input.isEmpty) {
            setState(() => error = '请输入地址');
            return;
          }
          setState(() {
            busy = true;
            error = null;
          });
          final result = await store.addSource(input, category: category);
          if (!dialogContext.mounted) return;
          setState(() => busy = false);
          if (!result.ok) {
            setState(() => error = result.message);
            return;
          }
          Navigator.of(dialogContext).pop();
          showToast(context, result.message);
          final doc = result.doc;
          if (doc != null) onOpenDoc(doc);
        }

        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 4),
          title: const Row(
            children: [
              AppLogo(size: 26),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  '添加订阅 / 链接',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            // 键盘弹出时可用高度变小，内容区独立滚动，避免说明文字压到操作按钮上
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    enabled: !busy,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      hintText: 'RSS 地址、站点主页或微信文章链接',
                      prefixIcon: Icon(Icons.link_rounded, size: 20),
                    ),
                    onSubmitted: (_) => submit(),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.error,
                        fontSize: 12.5,
                        height: 1.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Text(
                    '推荐订阅',
                    style: Theme.of(dialogContext).textTheme.labelMedium
                        ?.copyWith(
                      color: Theme.of(dialogContext)
                          .colorScheme
                          .onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in recommendedFeeds)
                        ActionChip(
                          label: Text(entry.$1),
                          onPressed: busy
                              ? null
                              : () {
                                  controller.text = entry.$2;
                                  submit();
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '支持粘贴微信公众号文章链接（mp.weixin.qq.com），将直接抓取正文阅读并可收藏分类。',
                    style:
                        Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                      color:
                          Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: busy ? null : submit,
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('添加'),
            ),
          ],
        );
      },
    ),
  );
}

/// 选择收藏分类。
Future<String?> showCategoryPicker(
  BuildContext context, {
  required List<BookmarkCategory> categories,
  String? currentId,
  String title = '选择分类',
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(title),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final category in categories)
                _CategoryOption(
                  category: category,
                  selected: category.id == currentId,
                  count: AppStore.instance.bookmarkCountOf(category.id),
                  onTap: () => Navigator.of(dialogContext).pop(category.id),
                ),
              const Divider(height: 18),
              ListTile(
                dense: true,
                leading: const Icon(Icons.add_rounded, size: 20),
                title: const Text('新建分类'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                onTap: () async {
                  final name = await showTextPrompt(
                    dialogContext,
                    title: '新建分类',
                    hint: '分类名称',
                  );
                  if (name == null || name.trim().isEmpty) return;
                  final created = AppStore.instance.createCategory(name);
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(created.id);
                  }
                },
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CategoryOption extends StatelessWidget {
  const _CategoryOption({
    required this.category,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final BookmarkCategory category;
  final bool selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = Color(category.color);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(category.name)),
            Text(
              '$count',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(width: 8),
            if (selected)
              Icon(Icons.check_rounded, size: 18, color: scheme.primary)
            else
              const SizedBox(width: 18),
          ],
        ),
      ),
    );
  }
}

/// 收藏分类管理。
Future<void> showCategoryManager(BuildContext context) async {
  final store = AppStore.instance;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) => AlertDialog(
        title: const Text('管理分类'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (store.categories.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('还没有分类'),
                ),
              for (final category in store.categories)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: Color(category.color),
                      shape: BoxShape.circle,
                    ),
                  ),
                  title: Text(category.name),
                  subtitle: Text(
                    '${store.bookmarkCountOf(category.id)} 个收藏'
                    '${category.isDefault ? ' · 默认' : ''}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TipIconButton(
                        icon: Icons.edit_outlined,
                        tooltip: '重命名',
                        onPressed: () async {
                          final name = await showTextPrompt(
                            dialogContext,
                            title: '重命名分类',
                            initial: category.name,
                          );
                          if (name == null || name.trim().isEmpty) return;
                          store.updateCategory(category.id, name: name);
                          setState(() {});
                        },
                      ),
                      TipIconButton(
                        icon: Icons.palette_outlined,
                        tooltip: '更换颜色',
                        onPressed: () async {
                          final color = await showColorPicker(
                            dialogContext,
                            current: category.color,
                          );
                          if (color == null) return;
                          store.updateCategory(category.id, color: color);
                          setState(() {});
                        },
                      ),
                      if (!category.isDefault)
                        TipIconButton(
                          icon: Icons.delete_outline_rounded,
                          tooltip: '删除',
                          onPressed: () async {
                            final ok = await showConfirmDialog(
                              dialogContext,
                              title: '删除分类',
                              message: '删除「${category.name}」后，其中的收藏会移动到「未分类」。',
                            );
                            if (!ok) return;
                            store.deleteCategory(category.id);
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final name = await showTextPrompt(
                dialogContext,
                title: '新建分类',
                hint: '分类名称',
              );
              if (name == null || name.trim().isEmpty) return;
              store.createCategory(name);
              setState(() {});
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('新建分类'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('完成'),
          ),
        ],
      ),
    ),
  );
}

/// 文本输入对话框。
Future<String?> showTextPrompt(
  BuildContext context, {
  required String title,
  String hint = '',
  String initial = '',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

/// 颜色选择。
Future<int?> showColorPicker(BuildContext context, {int? current}) {
  const palette = [
    0xFF5B6CFF,
    0xFF7C5CFF,
    0xFF10B981,
    0xFFF59E0B,
    0xFFEF4444,
    0xFF0EA5E9,
    0xFFEC4899,
    0xFF64748B,
    0xFF07C160,
    0xFF8B5CF6,
  ];
  return showDialog<int>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('选择颜色'),
      content: SizedBox(
        width: 300,
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final value in palette)
              InkWell(
                onTap: () => Navigator.of(dialogContext).pop(value),
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Color(value),
                    shape: BoxShape.circle,
                    border: current == value
                        ? Border.all(
                            color: Theme.of(dialogContext)
                                .colorScheme
                                .onSurface,
                            width: 2.5,
                          )
                        : null,
                  ),
                  child: current == value
                      ? const Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: Colors.white,
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('取消'),
        ),
      ],
    ),
  );
}

/// 二次确认。
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = '删除',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message, style: const TextStyle(height: 1.6)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmText),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// 更名订阅源。
Future<void> showRenameFeedDialog(BuildContext context, FeedSource feed) async {
  final name = await showTextPrompt(
    context,
    title: '重命名订阅源',
    initial: feed.title,
  );
  if (name == null || name.trim().isEmpty) return;
  AppStore.instance.renameFeed(feed.id, name);
}

/// 保存到收藏时的分类选择（带默认值）。
Future<void> showBookmarkDialog(
  BuildContext context, {
  required ReaderDoc doc,
}) async {
  final store = AppStore.instance;
  final existing = store.bookmarkOf(doc.url);
  final categoryId = await showCategoryPicker(
    context,
    categories: store.categories,
    currentId: existing?.categoryId,
    title: existing == null ? '收藏到分类' : '移动到分类',
  );
  if (categoryId == null) return;
  await store.saveBookmark(doc, categoryId: categoryId);
  if (!context.mounted) return;
  final name = store.categoryById(categoryId)?.name ?? '';
  showToast(context, '已收藏到「$name」');
}

/// 微信公众号文章输入（快捷入口）。
Future<void> showWechatLinkDialog(
  BuildContext context, {
  required ValueChanged<ReaderDoc> onOpenDoc,
}) async {
  final controller = TextEditingController();
  final url = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Row(
        children: [
          Icon(
            Icons.chat_bubble_rounded,
            size: 20,
            color: AppTheme.wechatGreen,
          ),
          SizedBox(width: 8),
          Text('阅读微信文章'),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 2,
              minLines: 1,
              decoration: const InputDecoration(
                hintText: '粘贴 mp.weixin.qq.com 文章链接',
              ),
              onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
            ),
            const SizedBox(height: 12),
            Text(
              '在微信中打开文章 → 右上角菜单 → 复制链接，粘贴到这里即可。',
              style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: const Text('打开'),
        ),
      ],
    ),
  );
  final normalized = url == null ? null : normalizeUrl(url);
  if (normalized == null) return;
  onOpenDoc(
    ReaderDoc(id: normalized, title: hostLabel(normalized), url: normalized),
  );
}
