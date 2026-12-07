import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../utils/utils.dart';
import 'article_extractor.dart';
import 'feed_parser.dart';
import 'network.dart';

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

  static final AppStore instance = AppStore._internal();

  static const String _prefix = 'antrss.v1';
  static const String _kFeeds = '$_prefix.feeds';
  static const String _kArticles = '$_prefix.articles';
  static const String _kBookmarks = '$_prefix.bookmarks';
  static const String _kCategories = '$_prefix.categories';
  static const String _kSettings = '$_prefix.settings';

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

  AppSettings _settings = const AppSettings();
  SharedPreferences? _prefs;
  Timer? _persistTimer;
  List<Article>? _sortedCache;
  bool _ready = false;
  bool _bulkRefreshing = false;

  bool get isReady => _ready;
  bool get isBulkRefreshing => _bulkRefreshing;
  AppSettings get settings => _settings;
  List<FeedSource> get feeds => List.unmodifiable(_feeds);
  List<BookmarkCategory> get categories => List.unmodifiable(_categories);
  List<Bookmark> get bookmarks => List.unmodifiable(_bookmarks);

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
      if (feed.id == id) return feed;
    }
    return null;
  }

  BookmarkCategory? categoryById(String id) {
    for (final category in _categories) {
      if (category.id == id) return category;
    }
    return null;
  }

  BookmarkCategory get defaultCategory => _categories.firstWhere(
    (c) => c.isDefault,
    orElse: () => _categories.isEmpty
        ? BookmarkCategory(
            id: BookmarkCategory.defaultCategoryId,
            name: '未分类',
            isDefault: true,
          )
        : _categories.first,
  );

  int bookmarkCountOf(String categoryId) =>
      _bookmarks.where((b) => b.categoryId == categoryId).length;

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

    if (_categories.isEmpty) _seedCategories();
    _invalidate();
    _ready = true;
    notifyListeners();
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
      await prefs.setString(_kSettings, jsonEncode(_settings.toJson()));
    } catch (_) {
      // 存储失败不阻断使用
    }
  }

  // ---------------------------------------------------------------------------
  // 设置
  // ---------------------------------------------------------------------------

  void updateSettings(AppSettings value) {
    _settings = value;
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
    if (_feeds.any((feed) => feed.url == url)) {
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
      if (feed.siteUrl.isEmpty) feed.siteUrl = parsed.siteUrl;
      feed.iconUrl ??= parsed.iconUrl;
      feed.lastFetchedAt = DateTime.now();
      feed.lastError = null;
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
    final queue = List<FeedSource>.from(_feeds);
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
    _feeds.removeWhere((feed) => feed.id == feedId);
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
    notifyListeners();
    _schedulePersist();
  }

  void setFeedCategory(String feedId, String category) {
    final feed = feedById(feedId);
    if (feed == null) return;
    feed.category = category;
    notifyListeners();
    _schedulePersist();
  }

  // ---------------------------------------------------------------------------
  // 阅读状态
  // ---------------------------------------------------------------------------

  void setRead(String articleId, bool read) {
    final article = _articleIndex[articleId];
    if (article == null) return;
    article.isRead = read;
    notifyListeners();
    _schedulePersist();
  }

  void toggleStar(String articleId) {
    final article = _articleIndex[articleId];
    if (article == null) return;
    article.isStarred = !article.isStarred;
    notifyListeners();
    _schedulePersist();
  }

  void markAllRead({String? feedId}) {
    for (final article in _articles) {
      if (feedId != null && article.sourceId != feedId) continue;
      article.isRead = true;
    }
    notifyListeners();
    _schedulePersist();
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

  bool isBookmarked(String url) =>
      _bookmarks.any((bookmark) => bookmark.url == url);

  Bookmark? bookmarkOf(String url) {
    for (final bookmark in _bookmarks) {
      if (bookmark.url == url) return bookmark;
    }
    return null;
  }

  /// 收藏一个链接；已收藏则只更新分类。
  Future<Bookmark> saveBookmark(ReaderDoc doc, {String? categoryId}) async {
    final existing = bookmarkOf(doc.url);
    if (existing != null) {
      if (categoryId != null) existing.categoryId = categoryId;
      notifyListeners();
      _schedulePersist();
      return existing;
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
    if (doc.sourceId.isNotEmpty) {
      final article = _articleIndex[doc.id];
      if (article != null && !article.isStarred) {
        article.isStarred = true;
      }
    }
    notifyListeners();
    _schedulePersist();
    if (bookmark.contentHtml.trim().isEmpty) {
      try {
        await resolveDocument(doc);
      } catch (_) {
        // 正文抓取失败不影响收藏
      }
    }
    return bookmark;
  }

  void setBookmarkCategory(String url, String categoryId) {
    final bookmark = bookmarkOf(url);
    if (bookmark == null) return;
    bookmark.categoryId = categoryId;
    notifyListeners();
    _schedulePersist();
  }

  void deleteBookmark(String url) {
    _bookmarks.removeWhere((bookmark) => bookmark.url == url);
    notifyListeners();
    _schedulePersist();
  }

  List<Bookmark> bookmarksIn(String? categoryId) {
    if (categoryId == null) return bookmarks;
    return _bookmarks.where((b) => b.categoryId == categoryId).toList();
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
    notifyListeners();
    _schedulePersist();
    return category;
  }

  void updateCategory(String id, {String? name, int? color}) {
    final category = categoryById(id);
    if (category == null) return;
    if (name != null && name.trim().isNotEmpty) category.name = name.trim();
    if (color != null) category.color = color;
    notifyListeners();
    _schedulePersist();
  }

  void deleteCategory(String id, {String? moveTo}) {
    final category = categoryById(id);
    if (category == null || category.isDefault) return;
    final target = moveTo ?? defaultCategory.id;
    for (final bookmark in _bookmarks) {
      if (bookmark.categoryId == id) bookmark.categoryId = target;
    }
    _categories.removeWhere((c) => c.id == id);
    notifyListeners();
    _schedulePersist();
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
    _seedCategories();
    _invalidate();
    _ready = true;
    await persistNow();
    notifyListeners();
  }
}
