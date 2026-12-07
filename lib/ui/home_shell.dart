import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../models/models.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../utils/utils.dart';
import 'app_filter.dart';
import 'articles_pane.dart';
import 'bookmarks_view.dart';
import 'dialogs.dart';
import 'feeds_view.dart';
import 'reader_view.dart';
import 'settings_view.dart';
import 'widgets/common.dart';

enum AppSection { articles, feeds, bookmarks, settings }

/// 应用主框架：宽屏侧边栏 + 双栏阅读，窄屏底部导航。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final store = AppStore.instance;

  AppSection _section = AppSection.articles;
  AppFilter _filter = const AppFilter.all();
  ReaderDoc? _doc;
  bool _booting = true;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await store.load();
    if (!mounted) return;
    setState(() => _booting = false);
    if (store.settings.refreshOnStart && store.feeds.isNotEmpty) {
      unawaited(store.refreshAll());
    }
  }

  bool get _isWide => MediaQuery.sizeOf(context).width >= 900;

  String get _filterTitle {
    final feedId = _filter.feedId;
    if (feedId != null) return store.feedById(feedId)?.title ?? '订阅源';
    if (_filter.isUnread) return '未读文章';
    if (_filter.isStarred) return '星标文章';
    return '全部文章';
  }

  void _openDoc(ReaderDoc doc, {bool fullPage = false}) {
    if (!fullPage && _isWide) {
      setState(() {
        // 从订阅/收藏/设置页发起打开时，需要切回文章分区才能看到阅读区
        _section = AppSection.articles;
        _doc = doc;
      });
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ReaderPage(doc: doc)));
  }

  void _openArticle(Article article) =>
      _openDoc(ReaderDoc.fromArticle(article));

  Future<void> _addSource() =>
      showAddSourceDialog(context, onOpenDoc: _openDoc);

  /// 拖拽来源可提供的格式：链接、纯文本、HTML 片段与本地文件。
  static const List<DataFormat> _dropFormats = [
    Formats.uri,
    Formats.plainText,
    Formats.htmlText,
    Formats.fileUri,
  ];

  /// 把整个窗口包成拖拽接收区域，拖入链接即打开对应文章。
  Widget _withDropTarget(Widget child) {
    return DropRegion(
      formats: _dropFormats,
      hitTestBehavior: HitTestBehavior.opaque,
      // 悬停阶段部分平台的 dataReader 还未就绪，先一律接受，
      // 落下后再从内容里解析链接并校验。
      onDropOver: (_) => DropOperation.copy,
      onDropEnter: (_) => setState(() => _dragging = true),
      onDropLeave: (_) => setState(() => _dragging = false),
      onDropEnded: (_) => setState(() => _dragging = false),
      onPerformDrop: _handleDrop,
      child: Stack(
        children: [
          child,
          if (_dragging) const Positioned.fill(child: _DropHint()),
        ],
      ),
    );
  }

  Future<void> _handleDrop(PerformDropEvent event) async {
    if (mounted) setState(() => _dragging = false);
    final url = await _readDroppedUrl(event);
    if (!mounted) return;
    if (url == null) {
      _showSnack('拖入的内容里没有可打开的文章链接');
      return;
    }
    final doc = ReaderDoc(id: url, title: hostLabel(url), url: url);
    if (_isWide) setState(() => _section = AppSection.articles);
    _openDoc(doc);
    _showSnack('正在打开拖入的文章…');
  }

  Future<String?> _readDroppedUrl(PerformDropEvent event) async {
    final direct = <String>[];
    final files = <DataReader>[];
    for (final item in event.session.items) {
      final reader = item.dataReader;
      if (reader == null) continue;
      if (reader.canProvide(Formats.uri)) {
        final value = await _readValue(reader, Formats.uri);
        final uri = value?.uri;
        if (uri != null) direct.add(uri.toString());
      }
      if (reader.canProvide(Formats.plainText)) {
        final text = await _readValue(reader, Formats.plainText);
        if (text != null) direct.addAll(extractHttpUrls(text));
      }
      if (reader.canProvide(Formats.htmlText)) {
        final html = await _readValue(reader, Formats.htmlText);
        if (html != null) direct.addAll(extractHttpUrls(html));
      }
      if (reader.canProvide(Formats.fileUri)) files.add(reader);
    }

    for (final candidate in direct) {
      final url = normalizeHttpUrl(candidate);
      if (url != null) return url;
    }
    for (final reader in files) {
      final content = await _readShortcutFile(reader);
      if (content == null) continue;
      for (final candidate in extractHttpUrls(content)) {
        final url = normalizeHttpUrl(candidate);
        if (url != null) return url;
      }
    }
    return null;
  }

  /// 读取拖入数据里的某个格式；不可用或超时都返回 null。
  Future<T?> _readValue<T extends Object>(
    DataReader reader,
    ValueFormat<T> format,
  ) {
    final completer = Completer<T?>();
    void complete(T? value) {
      if (!completer.isCompleted) completer.complete(value);
    }

    try {
      reader.getValue<T>(
        format,
        (value) => complete(value),
        onError: (_) => complete(null),
      );
    } catch (_) {
      complete(null);
    }
    return completer.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () => null,
    );
  }

  /// 读取拖入的 `.url` / `.txt` 快捷方式文件内容（浏览器与微信常以文件形式拖出）。
  Future<String?> _readShortcutFile(DataReader reader) async {
    String? name;
    try {
      name = (await reader.getSuggestedName())?.toLowerCase();
    } catch (_) {
      name = null;
    }
    if (name == null ||
        !(name.endsWith('.url') ||
            name.endsWith('.txt') ||
            name.endsWith('.webloc'))) {
      return null;
    }

    final completer = Completer<String?>();
    void complete(String? value) {
      if (!completer.isCompleted) completer.complete(value);
    }

    try {
      reader.getFile(Formats.plainTextFile, (file) async {
        try {
          final bytes = await file.readAll();
          complete(utf8.decode(bytes, allowMalformed: true));
        } catch (_) {
          complete(null);
        }
      }, onError: (_) => complete(null));
    } catch (_) {
      complete(null);
    }
    return completer.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () => null,
    );
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _selectFeed(FeedSource feed) {
    setState(() {
      _section = AppSection.articles;
      _filter = AppFilter(feedId: feed.id);
      _doc = null;
    });
  }

  void _selectFilter(AppFilter filter) {
    setState(() {
      _section = AppSection.articles;
      _filter = filter;
      _doc = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _withDropTarget(
      ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          if (_booting) return const _SplashScreen();
          final scheme = Theme.of(context).colorScheme;
          if (!_isWide) {
            return Scaffold(
              body: _buildSection(context, wide: false),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _section.index,
                onDestinationSelected: (index) {
                  setState(() {
                    _section = AppSection.values[index];
                    if (_section != AppSection.articles) _doc = null;
                  });
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.article_outlined),
                    selectedIcon: Icon(Icons.article_rounded),
                    label: '文章',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.rss_feed_outlined),
                    selectedIcon: Icon(Icons.rss_feed_rounded),
                    label: '订阅',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.bookmark_border_rounded),
                    selectedIcon: Icon(Icons.bookmark_rounded),
                    label: '收藏',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings_rounded),
                    label: '设置',
                  ),
                ],
              ),
            );
          }
          return Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 252,
                  child: _Sidebar(
                    section: _section,
                    filter: _filter,
                    onSection: (section) => setState(() {
                      _section = section;
                      if (section != AppSection.articles) _doc = null;
                    }),
                    onFilter: _selectFilter,
                    onSelectFeed: _selectFeed,
                    onAdd: _addSource,
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.4),
                ),
                Expanded(child: _buildSection(context, wide: true)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSection(BuildContext context, {required bool wide}) {
    switch (_section) {
      case AppSection.feeds:
        return FeedsView(onOpenFeed: _selectFeed);
      case AppSection.bookmarks:
        return BookmarksView(onOpen: (doc) => _openDoc(doc, fullPage: true));
      case AppSection.settings:
        return const SettingsView();
      case AppSection.articles:
        final articles = store.queryArticles(
          feedId: _filter.feedId,
          unreadOnly: _filter.unreadOnly,
          starredOnly: _filter.starredOnly,
        );
        final subtitle = _filter.feedId != null
            ? '${store.unreadCountOf(_filter.feedId!)} 篇未读 · 共 ${articles.length} 篇'
            : '${articles.length} 篇文章 · ${store.unreadCount} 篇未读';
        final pane = ArticlesPane(
          articles: articles,
          title: _filterTitle,
          subtitle: subtitle,
          filter: _filter,
          onFilterChanged: _selectFilter,
          onOpen: _openArticle,
          onRefreshAll: () => store.refreshAll(),
          onAddSource: _addSource,
          selectedId: _doc?.id,
          showFilterChips: !wide,
        );
        if (!wide || _doc == null) return pane;
        return LayoutBuilder(
          builder: (context, constraints) {
            // 宽度不足以容纳两栏时，直接整屏展示已打开的文章，
            // 避免用户以为「没有打开」（关闭按钮回到列表）。
            if (constraints.maxWidth < 780) {
              return ReaderView(
                key: ValueKey(_doc!.id),
                doc: _doc!,
                embedded: true,
                onClose: () => setState(() => _doc = null),
              );
            }
            return Row(
              children: [
                SizedBox(width: 392, child: pane),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: Theme.of(context).colorScheme.outlineVariant
                      .withValues(alpha: 0.4),
                ),
                Expanded(
                  child: ReaderView(
                    key: ValueKey(_doc!.id),
                    doc: _doc!,
                    embedded: true,
                    onClose: () => setState(() => _doc = null),
                  ),
                ),
              ],
            );
          },
        );
    }
  }
}

/// 拖拽进入窗口时的提示层。
class _DropHint extends StatelessWidget {
  const _DropHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ColoredBox(
      color: scheme.scrim.withValues(alpha: 0.32),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.primary.withValues(alpha: 0.4)),
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.2),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.move_to_inbox_rounded,
                size: 34,
                color: scheme.primary,
              ),
              const SizedBox(height: 10),
              Text('松开即可打开这篇文章', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                '支持微信文章链接、浏览器链接与 .url 快捷方式',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.section,
    required this.filter,
    required this.onSection,
    required this.onFilter,
    required this.onSelectFeed,
    required this.onAdd,
  });

  final AppSection section;
  final AppFilter filter;
  final ValueChanged<AppSection> onSection;
  final ValueChanged<AppFilter> onFilter;
  final ValueChanged<FeedSource> onSelectFeed;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final store = AppStore.instance;

    return Container(
      color: scheme.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
            child: Row(
              children: [
                const AppLogo(size: 32),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AntRSS',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      '专注阅读',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onAdd,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('添加订阅'),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _navTile(
                  context,
                  icon: Icons.inbox_rounded,
                  label: '全部文章',
                  count: store.unreadCount,
                  selected: section == AppSection.articles && filter.isAll,
                  onTap: () => onFilter(const AppFilter.all()),
                ),
                _navTile(
                  context,
                  icon: Icons.mark_email_unread_outlined,
                  label: '未读',
                  count: store.unreadCount,
                  selected: section == AppSection.articles && filter.isUnread,
                  onTap: () => onFilter(const AppFilter.unread()),
                ),
                _navTile(
                  context,
                  icon: Icons.star_rounded,
                  label: '星标',
                  count: store.starredCount,
                  selected: section == AppSection.articles && filter.isStarred,
                  onTap: () => onFilter(const AppFilter.starred()),
                ),
                _navTile(
                  context,
                  icon: Icons.bookmark_rounded,
                  label: '收藏夹',
                  count: store.bookmarks.length,
                  selected: section == AppSection.bookmarks,
                  onTap: () => onSection(AppSection.bookmarks),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '订阅源',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                      TipIconButton(
                        icon: Icons.rss_feed_rounded,
                        tooltip: '管理订阅源',
                        size: 15,
                        onPressed: () => onSection(AppSection.feeds),
                      ),
                    ],
                  ),
                ),
                if (store.feeds.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text(
                      '还没有订阅源',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  )
                else
                  for (final feed in store.feeds)
                    _feedTile(
                      context,
                      feed,
                      selected:
                          section == AppSection.articles &&
                          filter.feedId == feed.id,
                    ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                TipIconButton(
                  icon: store.isBulkRefreshing
                      ? Icons.sync_rounded
                      : Icons.refresh_rounded,
                  tooltip: '刷新全部',
                  onPressed: store.isBulkRefreshing
                      ? null
                      : () => store.refreshAll(),
                ),
                const Spacer(),
                TipIconButton(
                  icon: Icons.settings_outlined,
                  tooltip: '设置',
                  onPressed: () => onSection(AppSection.settings),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navTile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                ),
                CountBadge(count: selected ? 0 : count),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _feedTile(
    BuildContext context,
    FeedSource feed, {
    required bool selected,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final store = AppStore.instance;
    final unread = store.unreadCountOf(feed.id);
    final color = AppTheme.colorFor(feed.title);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0.5),
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.1)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: () => onSelectFeed(feed),
          borderRadius: BorderRadius.circular(9),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    feed.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: unread > 0
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurface.withValues(alpha: 0.86),
                    ),
                  ),
                ),
                if (feed.lastError != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: 12,
                      color: scheme.error,
                    ),
                  ),
                Text(
                  unread > 0 ? '$unread' : '',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppLogo(size: 56),
            const SizedBox(height: 20),
            Text(
              'AntRSS',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '正在载入本地数据…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
