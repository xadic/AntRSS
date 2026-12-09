import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../utils/utils.dart';
import 'article_extractor.dart';
import 'feed_parser.dart';
import 'network.dart';
import 'sync/sync_models.dart';

/// 添加订阅 / 链接的结果。
class AddSourceResult {
  const AddSourceResult({
    this.ok = true,
    this.feed,
    this.doc,
    this.message = '',
  });

  final bool ok;
  final FeedSource? feed;
  final ReaderDoc? doc;
  final String message;

  factory AddSourceResult.failure(String message) =>
      AddSourceResult(ok: false, message: message);

  factory AddSourceResult.success(FeedSource feed, String message) =>
      AddSourceResult(feed: feed, message: message);

  factory AddSourceResult.article(String url, String message) =>
      AddSourceResult(
        doc: ReaderDoc(id: url, title: hostLabel(url), url: url),
        message: message,
      );
}

/// 全局数据与业务状态。
class AppStore extends ChangeNotifier {
  AppStore._internal();

  /// 供测试使用的独立实例（不共享单例状态）。
  @visibleForTesting
  AppStore.forTesting();

  static final AppStore instance = AppStore._internal();

  static const String _prefix = 'antrss.v1';
  static const String _kFeeds = '$_prefix.feeds';
  static const String _kArticles = '$_prefix.articles';
  static const String _kBookmarks = '$_prefix.bookmarks';
  static const String _kCategories = '$_prefix.categories';
  static const String _kSettings = '$_prefix.settings';
  static const String _kStates = '$_prefix.states';
  static const String _kSyncMeta = '$_prefix.sync';

  /// 墓碑保留时长：超过这个时间的已删除数据不再需要同步。
  static const Duration tombstoneTtl = Duration(days: 30);

  late final NetworkService net = NetworkService(
    corsProxy: () => _settings.corsProxy,
    httpProxy: () => _settings.httpProxy,
  );

  final List<FeedSource> _feeds = [];
  final List<Article> _articles = [];
  final Map<String, Article> _articleIndex = {};
  final List<Bookmark> _bookmarks = [];
  final List<BookmarkCategory> _categories = [];
  final Set<String> _refreshing = {};
  final Map<String, ExtractedArticle> _docCache = {};

  /// 文章阅读状态（以规范化链接为 key），跨端同步已读/星标。
  final Map<String, ArticleState> _states = {};

  /// 待上传的变更，元素形如 `table\u0000key`。
  final Set<String> _dirty = {};

  AppSettings _settings = const AppSettings();
  SharedPreferences? _prefs;
  Timer? _persistTimer;
  List<Article>? _sortedCache;
  bool _ready = false;
  bool _bulkRefreshing = false;

  String _deviceId = '';
  int _syncCursor = 0;
  String? _syncUserId;
  int _settingsUpdatedAt = 0;

  bool get isReady => _ready;
  bool get isBulkRefreshing => _bulkRefreshing;
  AppSettings get settings => _settings;
  List<FeedSource> get feeds =>
      List.unmodifiable(_feeds.where((feed) => !feed.isDeleted));
  List<BookmarkCategory> get categories =>
      List.unmodifiable(_categories.where((category) => !category.isDeleted));
  List<Bookmark> get bookmarks =>
      List.unmodifiable(_bookmarks.where((bookmark) => !bookmark.isDeleted));

  bool isFeedRefreshing(String feedId) => _refreshing.contains(feedId);

  /// 按发布时间倒序的全部文章。
  List<Article> get articles {
    _sortedCache ??= List<Article>.from(_articles)
      ..sort((a, b) {
        final at = a.publishedAt ?? a.fetchedAt;
        final bt = b.publishedAt ?? b.fetchedAt;
        return bt.compareTo(at);
      });
    return _sortedCache!;
  }

  int get unreadCount => _articles.where((a) => !a.isRead).length;
  int get starredCount => _articles.where((a) => a.isStarred).length;

  int unreadCountOf(String feedId) =>
      _articles.where((a) => a.sourceId == feedId && !a.isRead).length;

  int articleCountOf(String feedId) =>
      _articles.where((a) => a.sourceId == feedId).length;

  Article? articleById(String id) => _articleIndex[id];

  FeedSource? feedById(String id) {
    for (final feed in _feeds) {
      if (feed.id == id && !feed.isDeleted) return feed;
    }
    return null;
  }

  BookmarkCategory? categoryById(String id) {
    for (final category in _categories) {
      if (category.id == id && !category.isDeleted) return category;
    }
    return null;
  }

  BookmarkCategory get defaultCategory {
    for (final category in _categories) {
      if (category.isDefault && !category.isDeleted) return category;
    }
    final visible = categories;
    return visible.isEmpty
        ? BookmarkCategory(
            id: BookmarkCategory.defaultCategoryId,
            name: '未分类',
            isDefault: true,
          )
        : visible.first;
  }

  int bookmarkCountOf(String categoryId) => _bookmarks
      .where((b) => !b.isDeleted && b.categoryId == categoryId)
      .length;

  /// 按条件筛选文章。
  List<Article> queryArticles({
    String? feedId,
    bool unreadOnly = false,
    bool starredOnly = false,
    String keyword = '',
  }) {
    final lower = keyword.trim().toLowerCase();
    return articles.where((article) {
      if (feedId != null && article.sourceId != feedId) return false;
      if (unreadOnly && article.isRead) return false;
      if (starredOnly && !article.isStarred) return false;
      if (lower.isNotEmpty) {
        final haystack =
            '${article.title} ${article.summary} ${article.sourceName}'
                .toLowerCase();
        if (!haystack.contains(lower)) return false;
      }
      return true;
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  Future<void> load() async {
    if (_ready) return;
    _prefs = await SharedPreferences.getInstance();
    final prefs = _prefs!;

    try {
      final metaRaw = prefs.getString(_kSyncMeta);
      if (metaRaw != null) {
        final meta = jsonDecode(metaRaw) as Map<String, dynamic>;
        _deviceId = (meta['deviceId'] as String?) ?? '';
        _syncCursor = (meta['cursor'] as num?)?.toInt() ?? 0;
        _syncUserId = meta['userId'] as String?;
        _settingsUpdatedAt = (meta['settingsUpdatedAt'] as num?)?.toInt() ?? 0;
        final dirty = meta['dirty'];
        if (dirty is List) {
          _dirty.addAll(dirty.whereType<String>());
        }
      }
    } catch (_) {}
    if (_deviceId.isEmpty) _deviceId = _newDeviceId();

    try {
      final settingsRaw = prefs.getString(_kSettings);
      if (settingsRaw != null) {
        _settings = AppSettings.fromJson(
          jsonDecode(settingsRaw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}

    try {
      final feedsRaw = prefs.getString(_kFeeds);
      if (feedsRaw != null) {
        for (final item in jsonDecode(feedsRaw) as List) {
          _feeds.add(FeedSource.fromJson(item as Map<String, dynamic>));
        }
      }
    } catch (_) {}

    try {
      final articlesRaw = prefs.getString(_kArticles);
      if (articlesRaw != null) {
        for (final item in jsonDecode(articlesRaw) as List) {
          final article = Article.fromJson(item as Map<String, dynamic>);
          _articles.add(article);
          _articleIndex[article.id] = article;
        }
      }
    } catch (_) {}

    try {
      final categoriesRaw = prefs.getString(_kCategories);
      if (categoriesRaw != null) {
        for (final item in jsonDecode(categoriesRaw) as List) {
          _categories.add(
            BookmarkCategory.fromJson(item as Map<String, dynamic>),
          );
        }
      }
    } catch (_) {}

    try {
      final bookmarksRaw = prefs.getString(_kBookmarks);
      if (bookmarksRaw != null) {
        for (final item in jsonDecode(bookmarksRaw) as List) {
          _bookmarks.add(Bookmark.fromJson(item as Map<String, dynamic>));
        }
      }
    } catch (_) {}

    try {
      final statesRaw = prefs.getString(_kStates);
      if (statesRaw != null) {
        for (final item in jsonDecode(statesRaw) as List) {
          final state = ArticleState.fromJson(item as Map<String, dynamic>);
          _states[state.articleKey] = state;
        }
      }
    } catch (_) {}

    _adoptLegacyStates();
    _pruneTombstones();
    _pruneStates();
    _pruneDirty();

    if (_categories.isEmpty) _seedCategories();
    _invalidate();
    _ready = true;
    notifyListeners();
  }

  String _newDeviceId() {
    // 注意：Web 上的位运算按 32 位处理，`1 << 32` 会变成 0，
    // 导致 nextInt(0) 抛 RangeError，这里使用 2^31-1 保证各平台一致。
    final random = Random().nextInt(0x7fffffff).toRadixString(36);
    return 'dev_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
        '_$random';
  }

  /// 旧版本把已读/星标直接存在文章里，这里为它们补一份同步状态，
  /// 保证首次开启同步时本机的阅读进度不会被远端覆盖。
  void _adoptLegacyStates() {
    final now = DateTime.now().millisecondsSinceEpoch;
    var adopted = false;
    for (final article in _articles) {
      if (!article.isRead && !article.isStarred) continue;
      final key = articleSyncKey(link: article.link, id: article.id);
      if (_states.containsKey(key)) continue;
      _states[key] = ArticleState(
        articleKey: key,
        isRead: article.isRead,
        isStarred: article.isStarred,
        updatedAt: now,
      );
      _dirty.add(_dirtyToken(SyncTables.articleStates, key));
      adopted = true;
    }
    if (adopted) _schedulePersist();
  }

  /// 只清理已上传且超过保留期的墓碑，避免删除操作在不同设备间“复活”。
  void _pruneTombstones() {
    final threshold = DateTime.now()
        .subtract(tombstoneTtl)
        .millisecondsSinceEpoch;
    bool stale(int? deletedAt, String table, String key) =>
        deletedAt != null &&
        deletedAt < threshold &&
        !_dirty.contains(_dirtyToken(table, key));
    _feeds.removeWhere(
      (feed) => stale(feed.deletedAt, SyncTables.feeds, feed.id),
    );
    _bookmarks.removeWhere(
      (bookmark) =>
          stale(bookmark.deletedAt, SyncTables.bookmarks, bookmark.id),
    );
    _categories.removeWhere(
      (category) =>
          stale(category.deletedAt, SyncTables.categories, category.id),
    );
  }

  /// 状态表按时间淘汰，避免长期使用后无限增长。
  void _pruneStates({int maxEntries = 20000}) {
    if (_states.length <= maxEntries) return;
    final entries = _states.values.toList()
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    final removeCount = _states.length - maxEntries;
    for (final state in entries.take(removeCount)) {
      _states.remove(state.articleKey);
      _dirty.remove(_dirtyToken(SyncTables.articleStates, state.articleKey));
    }
  }

  void _seedCategories() {
    _categories.addAll([
      BookmarkCategory(
        id: BookmarkCategory.defaultCategoryId,
        name: '未分类',
        color: 0xFF64748B,
        isDefault: true,
      ),
      BookmarkCategory(id: 'cat_tech', name: '技术', color: 0xFF5B6CFF),
      BookmarkCategory(id: 'cat_reading', name: '深度阅读', color: 0xFF10B981),
      BookmarkCategory(id: 'cat_later', name: '稍后读', color: 0xFFF59E0B),
    ]);
    _schedulePersist();
  }

  void _invalidate() => _sortedCache = null;

  // ---------------------------------------------------------------------------
  // 持久化
  // ---------------------------------------------------------------------------

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(persistNow());
    });
  }

  Future<void> persistNow() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString(
        _kFeeds,
        jsonEncode(_feeds.map((f) => f.toJson()).toList()),
      );
      await prefs.setString(
        _kArticles,
        jsonEncode(_articles.map((a) => a.toJson()).toList()),
      );
      await prefs.setString(
        _kBookmarks,
        jsonEncode(_bookmarks.map((b) => b.toJson()).toList()),
      );
      await prefs.setString(
        _kCategories,
        jsonEncode(_categories.map((c) => c.toJson()).toList()),
      );
      await prefs.setString(
        _kStates,
        jsonEncode(_states.values.map((s) => s.toJson()).toList()),
      );
      await prefs.setString(_kSettings, jsonEncode(_settings.toJson()));
      await prefs.setString(
        _kSyncMeta,
        jsonEncode({
          'deviceId': _deviceId,
          'cursor': _syncCursor,
          'userId': _syncUserId,
          'settingsUpdatedAt': _settingsUpdatedAt,
          'dirty': _dirty.toList(),
        }),
      );
    } catch (_) {
      // 存储失败不阻断使用
    }
  }

  // ---------------------------------------------------------------------------
  // 设置
  // ---------------------------------------------------------------------------

  void updateSettings(AppSettings value) {
    final before = syncedSettingsPayload(_settings);
    _settings = value;
    if (!mapEquals(before, syncedSettingsPayload(_settings))) {
      _settingsUpdatedAt = DateTime.now().millisecondsSinceEpoch;
      _markDirty(SyncTables.settings, SyncTables.settingsKey);
    }
    notifyListeners();
    _schedulePersist();
  }

  void setCorsProxy(String value) =>
      updateSettings(_settings.copyWith(corsProxy: value.trim()));

  void setHttpProxy(String value) =>
      updateSettings(_settings.copyWith(httpProxy: value.trim()));

  /// 测试当前代理配置是否可用，成功返回耗时与状态描述。
  Future<String> testConnectivity() async {
    final watch = Stopwatch()..start();
    final response = await net.fetchText(
      'https://news.ycombinator.com/rss',
      timeout: const Duration(seconds: 15),
      allowProxyFallback: false,
    );
    watch.stop();
    if (response.body.trim().isEmpty) {
      throw NetException('代理返回内容为空，请检查代理地址是否正确');
    }
    final size = (response.body.length / 1024).toStringAsFixed(1);
    return '连接成功 · HTTP ${response.statusCode} · $size KB · '
        '${watch.elapsedMilliseconds} ms';
  }

  // ---------------------------------------------------------------------------
  // 订阅源
  // ---------------------------------------------------------------------------

  /// 智能添加：依次尝试订阅源解析 → 站点订阅发现 → 作为文章打开。
  Future<AddSourceResult> addSource(String input, {String? category}) async {
    final url = normalizeUrl(input);
    if (url == null) return AddSourceResult.failure('请输入有效的链接或订阅地址');

    if (isWechatUrl(url)) {
      return AddSourceResult.article(url, '已识别为微信文章，正在打开…');
    }
    if (_feeds.any((feed) => feed.url == url && !feed.isDeleted)) {
      return AddSourceResult.failure('该订阅源已在列表中');
    }

    NetResponse response;
    try {
      response = await net.fetchText(url);
    } catch (error) {
      return AddSourceResult.failure('$error');
    }

    if (looksLikeFeed(response.body)) {
      try {
        final parsed = parseFeedXml(response.body, url);
        final feed = _insertFeed(parsed, url, category);
        return AddSourceResult.success(
          feed,
          '已添加「${feed.title}」，获取到 ${parsed.items.length} 篇文章',
        );
      } catch (error) {
        return AddSourceResult.failure('$error');
      }
    }

    final discovered = discoverFeedUrls(response.body, url);
    final added = <FeedSource>[];
    for (final candidate in discovered.take(2)) {
      if (_feeds.any((feed) => feed.url == candidate)) continue;
      try {
        final result = await net.fetchText(candidate);
        final parsed = parseFeedXml(result.body, candidate);
        added.add(_insertFeed(parsed, candidate, category));
      } catch (_) {
        // 忽略单个候选失败
      }
    }
    if (added.isNotEmpty) {
      return AddSourceResult.success(
        added.first,
        added.length == 1
            ? '已自动发现订阅源「${added.first.title}」'
            : '已自动发现并添加 ${added.length} 个订阅源',
      );
    }

    return AddSourceResult.article(url, '未发现订阅源，已作为文章链接打开');
  }

  FeedSource _insertFeed(ParsedFeed parsed, String url, String? category) {
    FeedSource? existing;
    for (final feed in _feeds) {
      if (feed.url == url) {
        existing = feed;
        break;
      }
    }
    if (existing != null) {
      // 重新添加曾被删除的订阅：清除墓碑并保留原有阅读状态。
      existing.title = parsed.title;
      existing.siteUrl = parsed.siteUrl;
      existing.iconUrl = parsed.iconUrl ?? existing.iconUrl;
      existing.description = parsed.description;
      if (category != null) existing.category = category;
      existing.deletedAt = null;
      _touchFeed(existing);
      _mergeItems(existing, parsed.items);
      _invalidate();
      notifyListeners();
      _schedulePersist();
      return existing;
    }
    final feed = FeedSource(
      id: url,
      title: parsed.title,
      url: url,
      siteUrl: parsed.siteUrl,
      iconUrl: parsed.iconUrl,
      description: parsed.description,
      category: category ?? '',
      lastFetchedAt: DateTime.now(),
    );
    _feeds.add(feed);
    _mergeItems(feed, parsed.items);
    _invalidate();
    _markDirty(SyncTables.feeds, feed.id);
    notifyListeners();
    _schedulePersist();
    return feed;
  }

  void _mergeItems(FeedSource feed, List<ParsedItem> items) {
    for (final item in items) {
      final key = item.link.isNotEmpty
          ? item.link
          : (item.guid.isNotEmpty ? item.guid : item.title);
      final id = '${feed.id}|$key';
      final existing = _articleIndex[id];
      if (existing != null) {
        if (existing.contentHtml.isEmpty && item.contentHtml.isNotEmpty) {
          existing.contentHtml = item.contentHtml;
        }
        continue;
      }
      final article = Article(
        id: id,
        sourceId: feed.id,
        sourceName: feed.title,
        title: item.title,
        link: item.link,
        author: item.author,
        summary: htmlToPlainText(item.summaryHtml),
        contentHtml: item.contentHtml,
        imageUrl: item.imageUrl,
        publishedAt: item.publishedAt,
      );
      // 已同步过的阅读状态要沿用到重新抓取到的文章上
      final state = _states[articleSyncKey(link: article.link, id: article.id)];
      if (state != null) {
        article.isRead = state.isRead;
        article.isStarred = state.isStarred;
      }
      _articles.add(article);
      _articleIndex[id] = article;
    }
    _trimFeed(feed.id);
    _invalidate();
  }

  void _trimFeed(String feedId) {
    final limit = _settings.maxArticlesPerFeed;
    final owned = _articles.where((a) => a.sourceId == feedId).toList()
      ..sort(
        (a, b) => (b.publishedAt ?? b.fetchedAt).compareTo(
          a.publishedAt ?? a.fetchedAt,
        ),
      );
    if (owned.length <= limit) return;
    for (final article in owned.skip(limit)) {
      if (article.isStarred) continue;
      _articles.remove(article);
      _articleIndex.remove(article.id);
    }
  }

  Future<String?> refreshFeed(FeedSource feed) async {
    if (_refreshing.contains(feed.id)) return null;
    _refreshing.add(feed.id);
    notifyListeners();
    try {
      final response = await net.fetchText(feed.url);
      final parsed = parseFeedXml(response.body, feed.url);
      var sharedChanged = false;
      if (feed.siteUrl.isEmpty && parsed.siteUrl.isNotEmpty) {
        feed.siteUrl = parsed.siteUrl;
        sharedChanged = true;
      }
      if (feed.iconUrl == null && parsed.iconUrl != null) {
        feed.iconUrl = parsed.iconUrl;
        sharedChanged = true;
      }
      if (feed.description.isEmpty && parsed.description.isNotEmpty) {
        feed.description = parsed.description;
        sharedChanged = true;
      }
      feed.lastFetchedAt = DateTime.now();
      feed.lastError = null;
      if (sharedChanged) _touchFeed(feed);
      _mergeItems(feed, parsed.items);
      _schedulePersist();
      return null;
    } catch (error) {
      feed.lastError = '$error';
      return '$error';
    } finally {
      _refreshing.remove(feed.id);
      notifyListeners();
    }
  }

  Future<void> refreshAll() async {
    if (_bulkRefreshing || _feeds.isEmpty) return;
    _bulkRefreshing = true;
    notifyListeners();
    final queue = List<FeedSource>.from(feeds);
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final feed = queue.removeAt(0);
        await refreshFeed(feed);
      }
    }

    try {
      await Future.wait(List.generate(3, (_) => worker()));
    } finally {
      _bulkRefreshing = false;
      notifyListeners();
      _schedulePersist();
    }
  }

  void removeFeed(String feedId) {
    final feed = feedById(feedId);
    if (feed == null) return;
    // 保留墓碑，让删除操作能同步到其他设备
    feed.deletedAt = DateTime.now().millisecondsSinceEpoch;
    _touchFeed(feed);
    _articles.removeWhere((article) => article.sourceId == feedId);
    _articleIndex.removeWhere((key, _) => key.startsWith('$feedId|'));
    _invalidate();
    notifyListeners();
    _schedulePersist();
  }

  void renameFeed(String feedId, String title) {
    final feed = feedById(feedId);
    if (feed == null) return;
    feed.title = title.trim().isEmpty ? feed.title : title.trim();
    _touchFeed(feed);
    notifyListeners();
    _schedulePersist();
  }

  void setFeedCategory(String feedId, String category) {
    final feed = feedById(feedId);
    if (feed == null) return;
    feed.category = category;
    _touchFeed(feed);
    notifyListeners();
    _schedulePersist();
  }

  /// 标记订阅源有共享字段变化（不含抓取时间、错误等本机状态）。
  void _touchFeed(FeedSource feed) {
    feed.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _markDirty(SyncTables.feeds, feed.id);
  }

  // ---------------------------------------------------------------------------
  // 阅读状态
  // ---------------------------------------------------------------------------

  void setRead(String articleId, bool read) {
    final article = _articleIndex[articleId];
    if (article == null || article.isRead == read) return;
    article.isRead = read;
    _recordState(article);
    notifyListeners();
    _schedulePersist();
  }

  void toggleStar(String articleId) {
    final article = _articleIndex[articleId];
    if (article == null) return;
    article.isStarred = !article.isStarred;
    _recordState(article);
    notifyListeners();
    _schedulePersist();
  }

  void markAllRead({String? feedId}) {
    var changed = false;
    for (final article in _articles) {
      if (feedId != null && article.sourceId != feedId) continue;
      if (article.isRead) continue;
      article.isRead = true;
      _recordState(article);
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    _schedulePersist();
  }

  /// 记录一篇文章的已读/星标状态，并加入待上传队列。
  void _recordState(Article article) {
    final key = articleSyncKey(link: article.link, id: article.id);
    _states[key] = ArticleState(
      articleKey: key,
      isRead: article.isRead,
      isStarred: article.isStarred,
    );
    _markDirty(SyncTables.articleStates, key);
  }

  // ---------------------------------------------------------------------------
  // 正文抓取
  // ---------------------------------------------------------------------------

  /// 抓取并补全文档正文（带内存缓存）。
  Future<ReaderDoc> resolveDocument(ReaderDoc doc, {bool force = false}) async {
    if (doc.url.isEmpty) return doc;
    // 已有足够长的正文（非摘要、且未被截断、且不含旧版公式 SVG）则直接使用
    if (!force &&
        doc.contentHtml.trim().isNotEmpty &&
        !doc.contentHtml.contains(truncatedContentMarker) &&
        !doc.contentHtml.contains(legacyMathSvgMarker) &&
        _plainLength(doc.contentHtml) > 260) {
      return doc;
    }

    var extracted = _docCache[doc.url];
    if (extracted == null || force) {
      final response = await net.fetchText(doc.url);
      extracted = isWechatUrl(doc.url)
          ? extractWechatArticle(response.body, doc.url)
          : extractArticle(response.body, doc.url);
      _docCache[doc.url] = extracted;
    }

    final merged = doc.copyWith(
      title: doc.title.trim().isEmpty || doc.title == hostLabel(doc.url)
          ? extracted.title
          : doc.title,
      author: doc.author.isEmpty ? extracted.author : doc.author,
      sourceName: doc.sourceName.isEmpty ? extracted.siteName : doc.sourceName,
      contentHtml: extracted.contentHtml,
      summary: doc.summary.isEmpty ? extracted.plainText : doc.summary,
      imageUrl: doc.imageUrl ?? extracted.imageUrl,
      publishedAt: doc.publishedAt ?? extracted.publishedAt,
    );
    _applyExtracted(doc, merged);
    return merged;
  }

  /// 粗略统计 HTML 的正文字数（用于判断是否只是摘要）。
  int _plainLength(String html) => html
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll(RegExp(r'\s+'), '')
      .length;

  void _applyExtracted(ReaderDoc source, ReaderDoc merged) {
    var changed = false;
    final article = _articleIndex[source.id];
    if (article != null) {
      // 空正文、被截断的正文或带旧版公式 SVG 的正文，都需要用新抓到的内容覆盖
      if (merged.contentHtml.trim().isNotEmpty &&
          (article.contentHtml.isEmpty ||
              article.contentHtml.contains(truncatedContentMarker) ||
              article.contentHtml.contains(legacyMathSvgMarker))) {
        article.contentHtml = merged.contentHtml;
        changed = true;
      }
      if (article.summary.isEmpty && merged.summary.isNotEmpty) {
        article.summary = merged.summary;
        changed = true;
      }
      if (article.imageUrl == null && merged.imageUrl != null) {
        article.imageUrl = merged.imageUrl;
        changed = true;
      }
    }
    for (final bookmark in _bookmarks) {
      if (bookmark.isDeleted) continue;
      if (bookmark.url == source.url &&
          (bookmark.contentHtml.isEmpty ||
              bookmark.contentHtml.contains(truncatedContentMarker) ||
              bookmark.contentHtml.contains(legacyMathSvgMarker))) {
        bookmark.contentHtml = merged.contentHtml;
        bookmark.summary = bookmark.summary.isEmpty
            ? merged.summary
            : bookmark.summary;
        bookmark.imageUrl ??= merged.imageUrl;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      _schedulePersist();
    }
  }

  // ---------------------------------------------------------------------------
  // 收藏
  // ---------------------------------------------------------------------------

  bool isBookmarked(String url) => bookmarkOf(url) != null;

  Bookmark? bookmarkOf(String url) {
    for (final bookmark in _bookmarks) {
      if (bookmark.url == url && !bookmark.isDeleted) return bookmark;
    }
    return null;
  }

  /// 收藏一个链接；已收藏则只更新分类。
  ///
  /// [fetchContent] 为 false 时不主动抓取正文，用于调用方已经抓过的情况。
  Future<Bookmark> saveBookmark(
    ReaderDoc doc, {
    String? categoryId,
    bool fetchContent = true,
  }) async {
    final existing = bookmarkOf(doc.url);
    if (existing != null) {
      if (categoryId != null) existing.categoryId = categoryId;
      _touchBookmark(existing);
      notifyListeners();
      _schedulePersist();
      return existing;
    }
    // 同链接的旧条目（可能已删除）直接复用，避免在同一 key 上产生两个墓碑
    Bookmark? previous;
    for (final bookmark in _bookmarks) {
      if (bookmark.url == doc.url) {
        previous = bookmark;
        break;
      }
    }
    if (previous != null) {
      previous
        ..title = doc.title.isEmpty ? hostLabel(doc.url) : doc.title
        ..sourceName = doc.sourceName
        ..author = doc.author
        ..summary = doc.summary.isEmpty ? previous.summary : doc.summary
        ..contentHtml = doc.contentHtml.isEmpty
            ? previous.contentHtml
            : doc.contentHtml
        ..imageUrl = doc.imageUrl ?? previous.imageUrl
        ..categoryId = categoryId ?? defaultCategory.id
        ..deletedAt = null;
      _touchBookmark(previous);
      _bookmarks
        ..remove(previous)
        ..insert(0, previous);
      notifyListeners();
      _schedulePersist();
      if (fetchContent && previous.contentHtml.trim().isEmpty) {
        try {
          await resolveDocument(doc);
        } catch (_) {}
      }
      return previous;
    }
    final bookmark = Bookmark(
      id: doc.url,
      title: doc.title.isEmpty ? hostLabel(doc.url) : doc.title,
      url: doc.url,
      sourceName: doc.sourceName,
      author: doc.author,
      summary: doc.summary,
      contentHtml: doc.contentHtml,
      imageUrl: doc.imageUrl,
      categoryId: categoryId ?? defaultCategory.id,
    );
    _bookmarks.insert(0, bookmark);
    _markDirty(SyncTables.bookmarks, bookmark.id);
    if (doc.sourceId.isNotEmpty) {
      final article = _articleIndex[doc.id];
      if (article != null && !article.isStarred) {
        article.isStarred = true;
        _recordState(article);
      }
    }
    notifyListeners();
    _schedulePersist();
    if (fetchContent && bookmark.contentHtml.trim().isEmpty) {
      try {
        await resolveDocument(doc);
      } catch (_) {
        // 正文抓取失败不影响收藏
      }
    }
    return bookmark;
  }

  /// 导入外部链接（浏览器 / 微信「用其他应用打开」）：
  /// 规范化链接、抓取正文，并默认收藏到「未分类」。
  ///
  /// 已经收藏过的链接不会改动其分类，直接复用原收藏。
  Future<({ReaderDoc doc, bool saved})> importExternalLink(String input) async {
    final normalized = normalizeUrl(input);
    if (normalized == null) {
      throw const FormatException('无法识别该链接');
    }
    final url = normalizeArticleUrl(normalized);
    final existing = bookmarkOf(url);
    if (existing != null) {
      final doc = existing.toDoc();
      try {
        return (doc: await resolveDocument(doc), saved: false);
      } catch (_) {
        // 抓取失败时仍可打开，阅读页会给出重试入口
        return (doc: doc, saved: false);
      }
    }
    var doc = ReaderDoc(id: url, title: hostLabel(url), url: url);
    try {
      doc = await resolveDocument(doc);
    } catch (_) {
      // 离线或抓取失败也先收藏，标题退回域名
    }
    await saveBookmark(
      doc,
      categoryId: BookmarkCategory.defaultCategoryId,
      fetchContent: false,
    );
    return (doc: doc, saved: true);
  }

  void setBookmarkCategory(String url, String categoryId) {
    final bookmark = bookmarkOf(url);
    if (bookmark == null) return;
    bookmark.categoryId = categoryId;
    _touchBookmark(bookmark);
    notifyListeners();
    _schedulePersist();
  }

  void deleteBookmark(String url) {
    final bookmark = bookmarkOf(url);
    if (bookmark == null) return;
    // 保留墓碑，让删除操作能同步到其他设备
    bookmark.deletedAt = DateTime.now().millisecondsSinceEpoch;
    _touchBookmark(bookmark);
    notifyListeners();
    _schedulePersist();
  }

  void _touchBookmark(Bookmark bookmark) {
    bookmark.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _markDirty(SyncTables.bookmarks, bookmark.id);
  }

  List<Bookmark> bookmarksIn(String? categoryId) {
    if (categoryId == null) return bookmarks;
    return bookmarks.where((b) => b.categoryId == categoryId).toList();
  }

  // ---------------------------------------------------------------------------
  // 收藏分类
  // ---------------------------------------------------------------------------

  BookmarkCategory createCategory(String name, {int color = 0xFF5B6CFF}) {
    final category = BookmarkCategory(
      id: 'cat_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim().isEmpty ? '新分类' : name.trim(),
      color: color,
    );
    _categories.add(category);
    _markDirty(SyncTables.categories, category.id);
    notifyListeners();
    _schedulePersist();
    return category;
  }

  void updateCategory(String id, {String? name, int? color}) {
    final category = categoryById(id);
    if (category == null) return;
    if (name != null && name.trim().isNotEmpty) category.name = name.trim();
    if (color != null) category.color = color;
    category.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _markDirty(SyncTables.categories, category.id);
    notifyListeners();
    _schedulePersist();
  }

  void deleteCategory(String id, {String? moveTo}) {
    final category = categoryById(id);
    if (category == null || category.isDefault) return;
    final target = moveTo ?? defaultCategory.id;
    for (final bookmark in _bookmarks) {
      if (bookmark.categoryId == id && !bookmark.isDeleted) {
        bookmark.categoryId = target;
        _touchBookmark(bookmark);
      }
    }
    // 保留墓碑，让删除操作能同步到其他设备
    category.deletedAt = DateTime.now().millisecondsSinceEpoch;
    category.updatedAt = category.deletedAt!;
    _markDirty(SyncTables.categories, category.id);
    notifyListeners();
    _schedulePersist();
  }

  // ---------------------------------------------------------------------------
  // 多端同步支持
  // ---------------------------------------------------------------------------

  /// 本机标识，参与 LWW 的平局裁决。
  String get deviceId => _deviceId;

  /// 已拉取到的服务端序号。
  int get syncCursor => _syncCursor;

  /// 游标所属的账号；切换账号时需要重置游标。
  String? get syncUserId => _syncUserId;

  bool get hasPendingChanges => _dirty.isNotEmpty;

  int get pendingChangeCount => _dirty.length;

  /// 读取某篇文章的同步状态（按规范化链接索引）。
  ArticleState? syncStateOf(String articleKey) => _states[articleKey];

  /// 测试用：直接放入一篇文章，避免依赖网络抓取。
  @visibleForTesting
  void debugInsertArticle(Article article) {
    _articles.add(article);
    _articleIndex[article.id] = article;
    _invalidate();
  }

  static String _dirtyToken(String table, String key) => '$table\u0000$key';

  void _markDirty(String table, String key) {
    _dirty.add(_dirtyToken(table, key));
    _schedulePersist();
  }

  /// 清理指向已不存在实体的脏标记（例如远端已删除、或墓碑已被回收）。
  void _pruneDirty() {
    _dirty.removeWhere((token) {
      final separator = token.indexOf('\u0000');
      if (separator <= 0) return true;
      return _versionOf(
            token.substring(0, separator),
            token.substring(separator + 1),
          ) ==
          null;
    });
  }

  void setSyncCursor(int cursor, {String? userId}) {
    _syncCursor = cursor;
    _syncUserId = userId;
    _schedulePersist();
  }

  /// 首次登录或重新登录时，把本机已有数据整体加入待上传队列。
  ///
  /// 不修改时间戳：服务端按 LWW 裁决，较旧的本机数据不会覆盖其他端的新修改。
  void markAllForUpload() {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final feed in _feeds) {
      if (feed.updatedAt == 0) feed.updatedAt = now;
      _dirty.add(_dirtyToken(SyncTables.feeds, feed.id));
    }
    for (final bookmark in _bookmarks) {
      if (bookmark.updatedAt == 0) bookmark.updatedAt = now;
      _dirty.add(_dirtyToken(SyncTables.bookmarks, bookmark.id));
    }
    for (final category in _categories) {
      if (category.updatedAt == 0) category.updatedAt = now;
      _dirty.add(_dirtyToken(SyncTables.categories, category.id));
    }
    for (final state in _states.values) {
      _dirty.add(_dirtyToken(SyncTables.articleStates, state.articleKey));
    }
    if (_settingsUpdatedAt > 0) {
      _dirty.add(_dirtyToken(SyncTables.settings, SyncTables.settingsKey));
    }
    _schedulePersist();
  }

  /// 生成当前待上传的行。
  List<SyncRow> buildPendingRows() {
    _pruneDirty();
    final rows = <SyncRow>[];
    for (final token in _dirty.toList()) {
      final separator = token.indexOf('\u0000');
      if (separator <= 0) continue;
      final row = _pendingRow(
        token.substring(0, separator),
        token.substring(separator + 1),
      );
      if (row != null) rows.add(row);
    }
    return rows;
  }

  SyncRow? _pendingRow(String table, String key) {
    switch (table) {
      case SyncTables.feeds:
        final feed = _rawFeedById(key);
        if (feed == null) return null;
        return SyncRow(
          table: table,
          key: key,
          payload: feed.isDeleted
              ? {'id': feed.id, 'url': feed.url}
              : (feed.toJson()
                  ..remove('lastFetchedAt')
                  ..remove('lastError')),
          updatedAt: feed.updatedAt,
          deletedAt: feed.deletedAt,
          deviceId: _deviceId,
        );
      case SyncTables.articleStates:
        final state = _states[key];
        if (state == null) return null;
        return SyncRow(
          table: table,
          key: key,
          payload: state.toJson(),
          updatedAt: state.updatedAt,
          deviceId: _deviceId,
        );
      case SyncTables.bookmarks:
        final bookmark = _rawBookmarkById(key);
        if (bookmark == null) return null;
        return SyncRow(
          table: table,
          key: key,
          payload: bookmark.isDeleted
              ? {'id': bookmark.id, 'url': bookmark.url}
              : {
                  'id': bookmark.id,
                  'title': bookmark.title,
                  'url': bookmark.url,
                  'sourceName': bookmark.sourceName,
                  'author': bookmark.author,
                  'summary': bookmark.summary,
                  'imageUrl': bookmark.imageUrl,
                  'categoryId': bookmark.categoryId,
                  'savedAt': bookmark.savedAt.toIso8601String(),
                  'updatedAt': bookmark.updatedAt,
                },
          updatedAt: bookmark.updatedAt,
          deletedAt: bookmark.deletedAt,
          deviceId: _deviceId,
        );
      case SyncTables.categories:
        final category = _rawCategoryById(key);
        if (category == null) return null;
        return SyncRow(
          table: table,
          key: key,
          payload: category.isDeleted ? {'id': category.id} : category.toJson(),
          updatedAt: category.updatedAt,
          deletedAt: category.deletedAt,
          deviceId: _deviceId,
        );
      case SyncTables.settings:
        if (key != SyncTables.settingsKey || _settingsUpdatedAt == 0) {
          return null;
        }
        return SyncRow(
          table: table,
          key: key,
          payload: syncedSettingsPayload(_settings),
          updatedAt: _settingsUpdatedAt,
          deviceId: _deviceId,
        );
      default:
        return null;
    }
  }

  /// 上传成功后清理待上传队列。
  ///
  /// 只清理“上传期间没有再次修改”的条目，避免丢失并发修改。
  void clearPendingRows(List<SyncRow> pushed) {
    for (final row in pushed) {
      final current = _versionOf(row.table, row.key);
      if (current == null ||
          (current.updatedAt == row.updatedAt &&
              current.deletedAt == row.deletedAt)) {
        _dirty.remove(_dirtyToken(row.table, row.key));
      }
    }
    _schedulePersist();
  }

  ({int updatedAt, int? deletedAt})? _versionOf(String table, String key) {
    switch (table) {
      case SyncTables.feeds:
        final feed = _rawFeedById(key);
        return feed == null
            ? null
            : (updatedAt: feed.updatedAt, deletedAt: feed.deletedAt);
      case SyncTables.articleStates:
        final state = _states[key];
        return state == null
            ? null
            : (updatedAt: state.updatedAt, deletedAt: null);
      case SyncTables.bookmarks:
        final bookmark = _rawBookmarkById(key);
        return bookmark == null
            ? null
            : (updatedAt: bookmark.updatedAt, deletedAt: bookmark.deletedAt);
      case SyncTables.categories:
        final category = _rawCategoryById(key);
        return category == null
            ? null
            : (updatedAt: category.updatedAt, deletedAt: category.deletedAt);
      case SyncTables.settings:
        return _settingsUpdatedAt == 0
            ? null
            : (updatedAt: _settingsUpdatedAt, deletedAt: null);
      default:
        return null;
    }
  }

  /// 应用服务端返回的变更（已由服务端按 LWW 裁决，只在更“新”时覆盖本地）。
  void applyRemoteRows(List<SyncRow> rows) {
    if (rows.isEmpty) return;
    var changed = false;
    Map<String, List<Article>>? articlesByKey;
    for (final row in rows) {
      try {
        switch (row.table) {
          case SyncTables.feeds:
            changed |= _applyRemoteFeed(row);
          case SyncTables.bookmarks:
            changed |= _applyRemoteBookmark(row);
          case SyncTables.categories:
            changed |= _applyRemoteCategory(row);
          case SyncTables.articleStates:
            articlesByKey ??= _articlesBySyncKey();
            changed |= _applyRemoteState(row, articlesByKey);
          case SyncTables.settings:
            changed |= _applyRemoteSettings(row);
        }
      } catch (_) {
        // 单行数据异常不应中断整次同步
      }
    }
    _pruneDirty();
    if (!changed) return;
    _invalidate();
    notifyListeners();
    _schedulePersist();
  }

  bool _applyRemoteFeed(SyncRow row) {
    if (!row.isDeleted &&
        (row.payload['id'] is! String || row.payload['url'] is! String)) {
      return false;
    }
    final local = _rawFeedById(row.key);
    if (local == null) {
      if (row.isDeleted) return false;
      final feed = FeedSource.fromJson(row.payload);
      _feeds.add(feed);
      return true;
    }
    if (!remoteRowWins(
      localUpdatedAt: local.updatedAt,
      localDeviceId: _deviceId,
      remoteUpdatedAt: row.updatedAt,
      remoteDeviceId: row.deviceId,
    )) {
      return false;
    }
    if (row.isDeleted) {
      _feeds.remove(local);
      _articles.removeWhere((article) => article.sourceId == local.id);
      _articleIndex.removeWhere((key, _) => key.startsWith('${local.id}|'));
      return true;
    }
    final incoming = FeedSource.fromJson(row.payload);
    local
      ..title = incoming.title
      ..url = incoming.url
      ..siteUrl = incoming.siteUrl
      ..iconUrl = incoming.iconUrl
      ..description = incoming.description
      ..category = incoming.category
      ..updatedAt = incoming.updatedAt
      ..deletedAt = null;
    return true;
  }

  bool _applyRemoteBookmark(SyncRow row) {
    if (!row.isDeleted &&
        (row.payload['id'] is! String || row.payload['url'] is! String)) {
      return false;
    }
    final local = _rawBookmarkById(row.key);
    if (local == null) {
      if (row.isDeleted) return false;
      _bookmarks.insert(0, Bookmark.fromJson(row.payload));
      return true;
    }
    if (!remoteRowWins(
      localUpdatedAt: local.updatedAt,
      localDeviceId: _deviceId,
      remoteUpdatedAt: row.updatedAt,
      remoteDeviceId: row.deviceId,
    )) {
      return false;
    }
    if (row.isDeleted) {
      _bookmarks.remove(local);
      return true;
    }
    final incoming = Bookmark.fromJson(row.payload);
    local
      ..title = incoming.title
      ..sourceName = incoming.sourceName
      ..author = incoming.author
      ..summary = incoming.summary
      ..imageUrl = incoming.imageUrl ?? local.imageUrl
      ..categoryId = incoming.categoryId
      ..updatedAt = incoming.updatedAt
      ..deletedAt = null;
    // 正文不参与同步，保留本机已缓存的版本
    return true;
  }

  bool _applyRemoteCategory(SyncRow row) {
    if (!row.isDeleted && row.payload['id'] is! String) return false;
    final local = _rawCategoryById(row.key);
    if (local == null) {
      if (row.isDeleted) return false;
      _categories.add(BookmarkCategory.fromJson(row.payload));
      return true;
    }
    if (!remoteRowWins(
      localUpdatedAt: local.updatedAt,
      localDeviceId: _deviceId,
      remoteUpdatedAt: row.updatedAt,
      remoteDeviceId: row.deviceId,
    )) {
      return false;
    }
    if (row.isDeleted) {
      if (local.isDefault) return false;
      var target = BookmarkCategory.defaultCategoryId;
      for (final category in _categories) {
        if (category.id != local.id && !category.isDeleted) {
          target = category.id;
          break;
        }
      }
      for (final bookmark in _bookmarks) {
        if (bookmark.categoryId == local.id && !bookmark.isDeleted) {
          bookmark.categoryId = target;
        }
      }
      _categories.remove(local);
      return true;
    }
    final incoming = BookmarkCategory.fromJson(row.payload);
    local
      ..name = incoming.name
      ..color = incoming.color
      ..updatedAt = incoming.updatedAt
      ..deletedAt = null;
    return true;
  }

  bool _applyRemoteState(
    SyncRow row,
    Map<String, List<Article>> articlesByKey,
  ) {
    if (!row.isDeleted && row.payload['articleKey'] is! String) return false;
    final local = _states[row.key];
    if (local != null &&
        !remoteRowWins(
          localUpdatedAt: local.updatedAt,
          localDeviceId: _deviceId,
          remoteUpdatedAt: row.updatedAt,
          remoteDeviceId: row.deviceId,
        )) {
      return false;
    }
    if (row.isDeleted) {
      _states.remove(row.key);
      var changed = false;
      for (final article in articlesByKey[row.key] ?? const <Article>[]) {
        if (article.isRead || article.isStarred) {
          article
            ..isRead = false
            ..isStarred = false;
          changed = true;
        }
      }
      return changed;
    }
    final incoming = ArticleState.fromJson(row.payload);
    _states[row.key] = ArticleState(
      articleKey: row.key,
      isRead: incoming.isRead,
      isStarred: incoming.isStarred,
      updatedAt: row.updatedAt,
    );
    var changed = false;
    for (final article in articlesByKey[row.key] ?? const <Article>[]) {
      if (article.isRead != incoming.isRead ||
          article.isStarred != incoming.isStarred) {
        article
          ..isRead = incoming.isRead
          ..isStarred = incoming.isStarred;
        changed = true;
      }
    }
    return changed;
  }

  bool _applyRemoteSettings(SyncRow row) {
    if (row.key != SyncTables.settingsKey || row.isDeleted) return false;
    if (!remoteRowWins(
      localUpdatedAt: _settingsUpdatedAt,
      localDeviceId: _deviceId,
      remoteUpdatedAt: row.updatedAt,
      remoteDeviceId: row.deviceId,
    )) {
      return false;
    }
    final before = syncedSettingsPayload(_settings);
    final merged = applySyncedSettings(_settings, row.payload);
    _settingsUpdatedAt = row.updatedAt;
    if (mapEquals(before, syncedSettingsPayload(merged))) return false;
    _settings = merged;
    return true;
  }

  Map<String, List<Article>> _articlesBySyncKey() {
    final map = <String, List<Article>>{};
    for (final article in _articles) {
      final key = articleSyncKey(link: article.link, id: article.id);
      (map[key] ??= []).add(article);
    }
    return map;
  }

  FeedSource? _rawFeedById(String id) {
    for (final feed in _feeds) {
      if (feed.id == id) return feed;
    }
    return null;
  }

  Bookmark? _rawBookmarkById(String id) {
    for (final bookmark in _bookmarks) {
      if (bookmark.id == id) return bookmark;
    }
    return null;
  }

  BookmarkCategory? _rawCategoryById(String id) {
    for (final category in _categories) {
      if (category.id == id) return category;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // 数据管理
  // ---------------------------------------------------------------------------

  Future<void> clearAllData() async {
    _feeds.clear();
    _articles.clear();
    _articleIndex.clear();
    _bookmarks.clear();
    _docCache.clear();
    _categories.clear();
    _states.clear();
    _dirty.clear();
    _seedCategories();
    _invalidate();
    _ready = true;
    await persistNow();
    notifyListeners();
  }
}
