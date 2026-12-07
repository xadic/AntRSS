/// AntRSS 数据模型
///
/// 所有模型均支持 JSON 序列化，用于本地持久化（shared_preferences）。
library;

/// 订阅源（RSS / Atom）。
class FeedSource {
  FeedSource({
    required this.id,
    required this.title,
    required this.url,
    this.siteUrl = '',
    this.iconUrl,
    this.description = '',
    this.category = '',
    DateTime? addedAt,
    this.lastFetchedAt,
    this.lastError,
  }) : addedAt = addedAt ?? DateTime.now();

  /// 唯一 ID，由订阅地址推导。
  final String id;

  /// 显示名称。
  String title;

  /// 订阅地址（feed url）。
  String url;

  /// 站点主页。
  String siteUrl;

  /// 站点图标。
  String? iconUrl;

  /// 站点描述。
  String description;

  /// 分组名称（可空）。
  String category;

  final DateTime addedAt;

  DateTime? lastFetchedAt;

  /// 最近一次抓取的错误信息。
  String? lastError;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'siteUrl': siteUrl,
    'iconUrl': iconUrl,
    'description': description,
    'category': category,
    'addedAt': addedAt.toIso8601String(),
    'lastFetchedAt': lastFetchedAt?.toIso8601String(),
    'lastError': lastError,
  };

  factory FeedSource.fromJson(Map<String, dynamic> json) => FeedSource(
    id: json['id'] as String,
    title: (json['title'] as String?) ?? '未命名订阅',
    url: json['url'] as String,
    siteUrl: (json['siteUrl'] as String?) ?? '',
    iconUrl: json['iconUrl'] as String?,
    description: (json['description'] as String?) ?? '',
    category: (json['category'] as String?) ?? '',
    addedAt: DateTime.tryParse((json['addedAt'] as String?) ?? ''),
    lastFetchedAt: DateTime.tryParse((json['lastFetchedAt'] as String?) ?? ''),
    lastError: json['lastError'] as String?,
  );

  FeedSource copyWith({String? title, String? category}) => FeedSource(
    id: id,
    title: title ?? this.title,
    url: url,
    siteUrl: siteUrl,
    iconUrl: iconUrl,
    description: description,
    category: category ?? this.category,
    addedAt: addedAt,
    lastFetchedAt: lastFetchedAt,
    lastError: lastError,
  );
}

/// 一篇文章（来自订阅源或手动添加的链接）。
class Article {
  Article({
    required this.id,
    required this.sourceId,
    required this.sourceName,
    required this.title,
    required this.link,
    this.author = '',
    this.summary = '',
    this.contentHtml = '',
    this.imageUrl,
    this.publishedAt,
    this.isRead = false,
    this.isStarred = false,
    DateTime? fetchedAt,
  }) : fetchedAt = fetchedAt ?? DateTime.now();

  final String id;

  /// 所属订阅源 ID；空字符串表示独立链接。
  final String sourceId;

  /// 来源名称（订阅名 / 公众号名 / 站点名）。
  final String sourceName;

  final String title;
  final String link;
  final String author;

  /// 纯文本摘要。
  String summary;

  /// 正文 HTML（可能为空，需要按需抓取）。
  String contentHtml;

  String? imageUrl;
  DateTime? publishedAt;

  bool isRead;
  bool isStarred;

  final DateTime fetchedAt;

  /// 是否来自微信公众号文章链接。
  bool get isWechat => isWechatUrl(link);

  Map<String, dynamic> toJson({int maxContentLength = 120000}) => {
    'id': id,
    'sourceId': sourceId,
    'sourceName': sourceName,
    'title': title,
    'link': link,
    'author': author,
    'summary': summary,
    'contentHtml': truncateHtml(contentHtml, maxContentLength),
    'imageUrl': imageUrl,
    'publishedAt': publishedAt?.toIso8601String(),
    'isRead': isRead,
    'isStarred': isStarred,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory Article.fromJson(Map<String, dynamic> json) => Article(
    id: json['id'] as String,
    sourceId: (json['sourceId'] as String?) ?? '',
    sourceName: (json['sourceName'] as String?) ?? '',
    title: (json['title'] as String?) ?? '无标题',
    link: (json['link'] as String?) ?? '',
    author: (json['author'] as String?) ?? '',
    summary: (json['summary'] as String?) ?? '',
    contentHtml: (json['contentHtml'] as String?) ?? '',
    imageUrl: json['imageUrl'] as String?,
    publishedAt: DateTime.tryParse((json['publishedAt'] as String?) ?? ''),
    isRead: (json['isRead'] as bool?) ?? false,
    isStarred: (json['isStarred'] as bool?) ?? false,
    fetchedAt: DateTime.tryParse((json['fetchedAt'] as String?) ?? ''),
  );

  Article copyWith({
    String? title,
    String? summary,
    String? contentHtml,
    String? imageUrl,
    bool? isRead,
    bool? isStarred,
  }) => Article(
    id: id,
    sourceId: sourceId,
    sourceName: sourceName,
    title: title ?? this.title,
    link: link,
    author: author,
    summary: summary ?? this.summary,
    contentHtml: contentHtml ?? this.contentHtml,
    imageUrl: imageUrl ?? this.imageUrl,
    publishedAt: publishedAt,
    isRead: isRead ?? this.isRead,
    isStarred: isStarred ?? this.isStarred,
    fetchedAt: fetchedAt,
  );
}

/// 阅读器文档：文章 / 微信文章 / 任意网页的统一视图模型。
class ReaderDoc {
  ReaderDoc({
    required this.id,
    required this.title,
    required this.url,
    this.author = '',
    this.sourceName = '',
    this.publishedAt,
    this.contentHtml = '',
    this.summary = '',
    this.imageUrl,
    this.sourceId = '',
    this.isStarred = false,
    this.isRead = false,
  });

  final String id;
  final String title;
  final String url;
  final String author;
  final String sourceName;
  final DateTime? publishedAt;
  final String contentHtml;
  final String summary;
  final String? imageUrl;
  final String sourceId;
  final bool isStarred;
  final bool isRead;

  bool get isWechat => isWechatUrl(url);

  ReaderDoc copyWith({
    String? title,
    String? author,
    String? sourceName,
    String? contentHtml,
    String? summary,
    String? imageUrl,
    DateTime? publishedAt,
    bool? isStarred,
    bool? isRead,
  }) => ReaderDoc(
    id: id,
    title: title ?? this.title,
    url: url,
    author: author ?? this.author,
    sourceName: sourceName ?? this.sourceName,
    publishedAt: publishedAt ?? this.publishedAt,
    contentHtml: contentHtml ?? this.contentHtml,
    summary: summary ?? this.summary,
    imageUrl: imageUrl ?? this.imageUrl,
    sourceId: sourceId,
    isStarred: isStarred ?? this.isStarred,
    isRead: isRead ?? this.isRead,
  );

  factory ReaderDoc.fromArticle(Article a) => ReaderDoc(
    id: a.id,
    title: a.title,
    url: a.link,
    author: a.author,
    sourceName: a.sourceName,
    publishedAt: a.publishedAt,
    contentHtml: a.contentHtml,
    summary: a.summary,
    imageUrl: a.imageUrl,
    sourceId: a.sourceId,
    isStarred: a.isStarred,
    isRead: a.isRead,
  );
}

/// 收藏分类。
class BookmarkCategory {
  static const String defaultCategoryId = 'cat_default';

  BookmarkCategory({
    required this.id,
    required this.name,
    this.color = 0xFF5B6CFF,
    this.isDefault = false,
  });

  final String id;
  String name;

  /// ARGB 颜色值。
  int color;

  /// 默认分类不可删除。
  final bool isDefault;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'isDefault': isDefault,
  };

  factory BookmarkCategory.fromJson(Map<String, dynamic> json) =>
      BookmarkCategory(
        id: json['id'] as String,
        name: (json['name'] as String?) ?? '未命名',
        color: (json['color'] as int?) ?? 0xFF5B6CFF,
        isDefault: (json['isDefault'] as bool?) ?? false,
      );
}

/// 收藏条目（可分类）。
class Bookmark {
  Bookmark({
    required this.id,
    required this.title,
    required this.url,
    this.sourceName = '',
    this.author = '',
    this.summary = '',
    this.contentHtml = '',
    this.imageUrl,
    this.categoryId = defaultCategoryId,
    DateTime? savedAt,
  }) : savedAt = savedAt ?? DateTime.now();

  static const String defaultCategoryId = 'cat_default';

  final String id;
  String title;
  final String url;
  String sourceName;
  String author;
  String summary;
  String contentHtml;
  String? imageUrl;
  String categoryId;
  final DateTime savedAt;

  bool get isWechat => isWechatUrl(url);

  Map<String, dynamic> toJson({int maxContentLength = 300000}) => {
    'id': id,
    'title': title,
    'url': url,
    'sourceName': sourceName,
    'author': author,
    'summary': summary,
    'contentHtml': truncateHtml(contentHtml, maxContentLength),
    'imageUrl': imageUrl,
    'categoryId': categoryId,
    'savedAt': savedAt.toIso8601String(),
  };

  factory Bookmark.fromJson(Map<String, dynamic> json) => Bookmark(
    id: json['id'] as String,
    title: (json['title'] as String?) ?? '未命名',
    url: (json['url'] as String?) ?? '',
    sourceName: (json['sourceName'] as String?) ?? '',
    author: (json['author'] as String?) ?? '',
    summary: (json['summary'] as String?) ?? '',
    contentHtml: (json['contentHtml'] as String?) ?? '',
    imageUrl: json['imageUrl'] as String?,
    categoryId: (json['categoryId'] as String?) ?? defaultCategoryId,
    savedAt: DateTime.tryParse((json['savedAt'] as String?) ?? ''),
  );

  ReaderDoc toDoc() => ReaderDoc(
    id: id,
    title: title,
    url: url,
    author: author,
    sourceName: sourceName,
    contentHtml: contentHtml,
    summary: summary,
    imageUrl: imageUrl,
    isStarred: true,
  );
}

/// 应用设置。
class AppSettings {
  const AppSettings({
    this.corsProxy = '',
    this.httpProxy = '',
    this.themeMode = 'system',
    this.readerFontSize = 17.0,
    this.maxArticlesPerFeed = 120,
    this.refreshOnStart = true,
    this.markReadOnOpen = true,
  });

  /// CORS 代理前缀，支持 `{url}` 占位符。Web 端必须配置。
  final String corsProxy;

  /// HTTP 代理地址（如 `127.0.0.1:7890`），仅桌面端与 Android 生效。
  final String httpProxy;

  /// system / light / dark
  final String themeMode;

  final double readerFontSize;
  final int maxArticlesPerFeed;
  final bool refreshOnStart;
  final bool markReadOnOpen;

  AppSettings copyWith({
    String? corsProxy,
    String? httpProxy,
    String? themeMode,
    double? readerFontSize,
    int? maxArticlesPerFeed,
    bool? refreshOnStart,
    bool? markReadOnOpen,
  }) => AppSettings(
    corsProxy: corsProxy ?? this.corsProxy,
    httpProxy: httpProxy ?? this.httpProxy,
    themeMode: themeMode ?? this.themeMode,
    readerFontSize: readerFontSize ?? this.readerFontSize,
    maxArticlesPerFeed: maxArticlesPerFeed ?? this.maxArticlesPerFeed,
    refreshOnStart: refreshOnStart ?? this.refreshOnStart,
    markReadOnOpen: markReadOnOpen ?? this.markReadOnOpen,
  );

  Map<String, dynamic> toJson() => {
    'corsProxy': corsProxy,
    'httpProxy': httpProxy,
    'themeMode': themeMode,
    'readerFontSize': readerFontSize,
    'maxArticlesPerFeed': maxArticlesPerFeed,
    'refreshOnStart': refreshOnStart,
    'markReadOnOpen': markReadOnOpen,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    corsProxy: (json['corsProxy'] as String?) ?? '',
    httpProxy: (json['httpProxy'] as String?) ?? '',
    themeMode: (json['themeMode'] as String?) ?? 'system',
    readerFontSize: (json['readerFontSize'] as num?)?.toDouble() ?? 17.0,
    maxArticlesPerFeed: (json['maxArticlesPerFeed'] as num?)?.toInt() ?? 120,
    refreshOnStart: (json['refreshOnStart'] as bool?) ?? true,
    markReadOnOpen: (json['markReadOnOpen'] as bool?) ?? true,
  );
}

/// 正文被截断时追加的标记，用于判断是否需要重新抓取。
const String truncatedContentMarker = '［正文过长，已省略后续内容］';

/// 旧版抽取遗留的 MathJax SVG 痕迹：公式被渲染成 `<g data-mml-node="...">`，
/// 其中的 LaTeX 源码已被清空，命中该标记的缓存正文需要重新抓取。
const String legacyMathSvgMarker = 'data-mml-node';

/// 按标签边界安全截断 HTML，避免出现半截标签导致渲染错乱。
String truncateHtml(String html, int max) {
  if (html.length <= max) return html;
  var cut = max;
  final lastTagEnd = html.lastIndexOf('>', cut);
  if (lastTagEnd > cut ~/ 2) cut = lastTagEnd + 1;
  final lastOpenBracket = html.lastIndexOf('<', cut);
  final lastCloseBracket = html.lastIndexOf('>', cut);
  // 截断点落在标签中间时回退到该标签之前
  if (lastOpenBracket > lastCloseBracket) cut = lastOpenBracket;
  if (cut <= 0) return html;
  return '${html.substring(0, cut)}<p>$truncatedContentMarker'
      '请在阅读页右上角「⋯ → 重新抓取正文」查看完整内容。</p>';
}

/// 是否为微信公众号文章链接。
bool isWechatUrl(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return host == 'mp.weixin.qq.com' || host.endsWith('.mp.weixin.qq.com');
}
