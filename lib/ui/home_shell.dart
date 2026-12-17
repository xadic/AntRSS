import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/intent_links.dart';
import '../services/store.dart';
import '../services/sync/sync_controller.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import '../utils/utils.dart';
import 'app_filter.dart';
import 'articles_pane.dart';
import 'bookmarks_view.dart';
import 'dialogs.dart';
import 'feeds_view.dart';
import 'reader_view.dart';
import 'settings_view.dart';
import 'spaces_view.dart';
import 'update_dialog.dart';
import 'widgets/common.dart';

enum AppSection { articles, feeds, spaces, bookmarks, settings }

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
  String? _bootError;

  /// 「用其他应用打开」传入的链接（启动未完成时先缓存）。
  StreamSubscription<String>? _linkSub;
  final List<String> _pendingLinks = <String>[];
  String? _lastLink;
  DateTime? _lastLinkAt;

  @override
  void initState() {
    super.initState();
    _boot();
    _linkSub = IntentLinks.instance.links.listen(_onExternalLink);
    unawaited(IntentLinks.instance.attach());
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      await store.load();
      // 同步未配置时内部会直接禁用，不影响离线使用
      unawaited(SyncController.instance.init());
    } catch (error) {
      if (mounted) {
        setState(() => _bootError = '载入本地数据失败：$error');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _booting = false);
    if (_pendingLinks.isNotEmpty) {
      final pending = List<String>.of(_pendingLinks);
      _pendingLinks.clear();
      for (final link in pending) {
        unawaited(_openExternalLink(link));
      }
    }
    if (store.settings.refreshOnStart && store.feeds.isNotEmpty) {
      unawaited(store.refreshAll());
    }
    if (store.settings.checkUpdatesOnStart) {
      unawaited(_checkUpdatesOnBoot());
    }
  }

  /// 启动时静默检查更新：失败不打扰，有新版才提示；「稍后」会记住该版本。
  Future<void> _checkUpdatesOnBoot() async {
    final result = await UpdateService.instance.check();
    if (!mounted || !result.hasUpdate) return;
    final info = result.info;
    if (info == null || info.version == store.settings.skippedUpdateVersion) {
      return;
    }
    await showUpdateDialog(
      context,
      result,
      onLater: () => store.updateSettings(
        store.settings.copyWith(skippedUpdateVersion: info.version),
      ),
    );
  }

  void _retryBoot() {
    setState(() {
      _bootError = null;
      _booting = true;
    });
    unawaited(_boot());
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

  /// 系统「用其他应用打开」送来的链接：解析正文并默认收藏到「未分类」。
  void _onExternalLink(String raw) {
    final url = normalizeUrl(raw);
    if (url == null) return;
    final now = DateTime.now();
    final last = _lastLinkAt;
    // 同一条链接短时间内可能被重复送达（冷启动 + onNewIntent）
    if (_lastLink == url &&
        last != null &&
        now.difference(last) < const Duration(seconds: 3)) {
      return;
    }
    _lastLink = url;
    _lastLinkAt = now;
    if (_booting) {
      _pendingLinks.add(url);
      return;
    }
    unawaited(_openExternalLink(url));
  }

  Future<void> _openExternalLink(String url) async {
    if (!mounted) return;
    showToast(context, '正在打开链接…');
    final ({ReaderDoc doc, bool saved}) result;
    try {
      result = await store.importExternalLink(url);
    } catch (error) {
      if (!mounted) return;
      showToast(context, '无法打开该链接：$error');
      return;
    }
    if (!mounted) return;
    _openDoc(result.doc);
    showToast(context, result.saved ? '已收藏到「未分类」' : '已打开收藏的文章');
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
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (_booting) {
          return _SplashScreen(error: _bootError, onRetry: _retryBoot);
        }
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
                  icon: Icon(Icons.groups_2_outlined),
                  selectedIcon: Icon(Icons.groups_2_rounded),
                  label: '空间',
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
                child: SafeArea(
                  bottom: false,
                  right: false,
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
    );
  }

  Widget _buildSection(BuildContext context, {required bool wide}) {
    switch (_section) {
      case AppSection.feeds:
        return FeedsView(onOpenFeed: _selectFeed);
      case AppSection.spaces:
        return SpacesView(
          onOpenSettings: () => setState(() {
            _section = AppSection.settings;
            _doc = null;
          }),
        );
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
        // 文章页没有 AppBar，需要自己避开状态栏与刘海屏安全区
        if (!wide || _doc == null) {
          return SafeArea(bottom: wide, child: pane);
        }
        return SafeArea(
          bottom: wide,
          child: LayoutBuilder(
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
          ),
        );
    }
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
                _navTile(
                  context,
                  icon: Icons.groups_2_outlined,
                  label: '共享空间',
                  count: 0,
                  selected: section == AppSection.spaces,
                  onTap: () => onSection(AppSection.spaces),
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
  const _SplashScreen({this.error, this.onRetry});

  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = error;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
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
                message ?? '正在载入本地数据…',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: message == null
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.error,
                  height: 1.5,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 12),
                TextButton(onPressed: onRetry, child: const Text('重试')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
