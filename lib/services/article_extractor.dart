import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../utils/utils.dart';
import 'feed_parser.dart';
import 'network.dart';

/// 从网页中抽取出的阅读内容。
class ExtractedArticle {
  ExtractedArticle({
    required this.title,
    required this.contentHtml,
    this.author = '',
    this.siteName = '',
    this.imageUrl,
    this.publishedAt,
    this.plainText = '',
  });

  final String title;
  final String contentHtml;
  final String author;
  final String siteName;
  final String? imageUrl;
  final DateTime? publishedAt;
  final String plainText;
}

const List<String> _contentSelectors = [
  '#js_content', // 微信公众号正文
  '.rich_media_content',
  'article',
  '[itemprop="articleBody"]',
  '.article-content',
  '.article_content',
  '.post-content',
  '.entry-content',
  '.markdown-body',
  '#article',
  '#content',
  '.content',
  'main',
];

const List<String> _dropSelectors = [
  'script',
  'style',
  'noscript',
  'form',
  'nav',
  'header',
  'footer',
  'aside',
  '.comment',
  '.comments',
  '.share',
  '.advertisement',
  '.ads',
  '.related',
  '.qrcode',
  '.reward',
  // 微信公众号常见的正文外组件
  '#js_pc_qr_code',
  '.qr_code_pc',
  '.rich_media_tool',
  '.rich_media_area_extra',
  '.article-tag__list',
  '.reward_area',
  '.reward_area_carry_whitelist_area',
  '.js_ad_link',
  '.mpda_bottom_container',
];

/// 内联样式白名单：只保留影响排版、体积小的声明。
///
/// 微信正文里大量使用 `opacity`/`visibility`/`animation`/`transform` 做进场动画，
/// 抓取到的静态 HTML 若保留这些声明，会出现「内容存在但不可见」或体积暴涨。
const Set<String> _keepStyleProps = {
  'font-weight',
  'font-style',
  'text-align',
  'text-decoration',
  'text-indent',
  'color',
  'background-color',
  'font-size',
  'line-height',
};

/// 解析任意网页，抽取标题、正文、作者、封面等。
ExtractedArticle extractArticle(String html, String url) {
  final document = html_parser.parse(html);

  _assertReadable(document, url);

  final title = _extractTitle(document, url);
  final siteName =
      _meta(document, 'og:site_name') ??
      _text(document.querySelector('.rich_media_meta_nickname')) ??
      _text(document.querySelector('#js_name')) ??
      hostLabel(url);
  final author =
      _text(document.querySelector('#js_name')) ??
      _meta(document, 'author') ??
      _text(document.querySelector('.rich_media_meta_text')) ??
      '';
  final image =
      _meta(document, 'og:image') ??
      _meta(document, 'twitter:image') ??
      _firstImage(document.body?.outerHtml ?? '');
  final publishedAt = parseDateString(
    _meta(document, 'article:published_time') ??
        _meta(document, 'og:release_date') ??
        _text(document.querySelector('#publish_time')) ??
        _firstMatch(html, r'var\s+ct\s*=\s*"?(\d{10})"?'),
  );

  dom.Element? body;
  for (final selector in _contentSelectors) {
    final candidate = document.querySelector(selector);
    if (candidate != null && (candidate.text.trim().length > 80)) {
      body = candidate;
      break;
    }
  }
  body ??= _largestTextBlock(document);

  String contentHtml = '';
  if (body != null) {
    _cleanNode(body);
    contentHtml = _serialize(body, url);
  }
  if (contentHtml.trim().isEmpty) {
    contentHtml =
        '<p>${_escape(title)}</p>'
        '<p>该页面无法直接提取正文，请点击右上角「用浏览器打开」查看原文。</p>';
  }

  return ExtractedArticle(
    title: title,
    contentHtml: contentHtml,
    author: author,
    siteName: siteName,
    imageUrl: image,
    publishedAt: publishedAt,
    plainText: collapseText(
      (body?.text ?? '').replaceAll(RegExp(r'\s+'), ' '),
      maxLength: 400,
    ),
  );
}

/// 微信文章专用解析入口：html 为文章页源码。
ExtractedArticle extractWechatArticle(String html, String url) {
  if (html.contains('js_verify') || html.contains('环境异常')) {
    throw NetException('微信提示「环境异常」，请在浏览器中打开原文后重试');
  }
  if (html.contains('该内容已被发布者删除') || html.contains('此内容因违规无法查看')) {
    throw NetException('该微信文章已被删除或无法访问');
  }
  return extractArticle(html, url);
}

void _assertReadable(dom.Document document, String url) {
  final text = document.body?.text ?? '';
  if (text.trim().length > 200) return;
  if (document.querySelector('#js_content') != null) return;
  throw NetException('页面内容为空或需要登录，无法提取正文：${hostLabel(url)}');
}

String _extractTitle(dom.Document document, String url) {
  final og = _meta(document, 'og:title');
  if (og != null && og.trim().isNotEmpty) return og.trim();
  final activityName = _text(document.querySelector('#activity-name'));
  if (activityName != null && activityName.isNotEmpty) return activityName;
  final h1 = _text(document.querySelector('h1'));
  if (h1 != null && h1.isNotEmpty && h1.length < 120) return h1;
  final rawTitle = _text(document.querySelector('title')) ?? hostLabel(url);
  return rawTitle.replaceAll(RegExp(r'\s*[-|_]\s*[^-|_]{2,20}$'), '').trim();
}

String? _meta(dom.Document document, String key) {
  final byProperty = document.querySelector('meta[property="$key"]');
  final byName = document.querySelector('meta[name="$key"]');
  final element = byProperty ?? byName;
  final content = element?.attributes['content']?.trim();
  return (content == null || content.isEmpty) ? null : content;
}

String? _text(dom.Element? element) {
  final value = element?.text.trim().replaceAll(RegExp(r'\s+'), ' ');
  return (value == null || value.isEmpty) ? null : value;
}

String? _firstMatch(String input, String pattern) {
  final match = RegExp(pattern).firstMatch(input);
  return match?.group(1);
}

String? _firstImage(String html) {
  if (html.isEmpty) return null;
  final match = RegExp(
    r'''<img[^>]+(?:data-src|src)=["']([^"']+\.(?:jpg|jpeg|png|webp|gif)[^"']*)["']''',
    caseSensitive: false,
  ).firstMatch(html);
  final url = match?.group(1);
  return (url == null || url.isEmpty) ? null : url;
}

dom.Element? _largestTextBlock(dom.Document document) {
  final body = document.body;
  if (body == null) return null;
  dom.Element? best;
  var bestText = 0;
  for (final candidate in body.querySelectorAll('div,section,td')) {
    final length = candidate.text.trim().length;
    if (length > bestText) {
      bestText = length;
      best = candidate;
    }
  }
  return bestText > 200 ? best : body;
}

/// 递归清理节点：移除脚本、样式、广告以及各类内联噪音。
void _cleanNode(dom.Element node) {
  for (final selector in _dropSelectors) {
    for (final element in node.querySelectorAll(selector)) {
      element.remove();
    }
  }

  // 内嵌视频/音频等 iframe 无法渲染，保留一个可追溯的提示而不是整段消失
  for (final frame in node.querySelectorAll('iframe').toList()) {
    final source =
        (frame.attributes['data-src'] ?? frame.attributes['src'] ?? '').trim();
    final placeholder = dom.Element.tag('p');
    placeholder.text = source.isEmpty
        ? '［此处为嵌入内容，请点击「查看原文」］'
        : '［此处为嵌入内容：$source］';
    frame.replaceWith(placeholder);
  }

  // MathJax 等把公式渲染成内联 SVG，HTML 渲染器不支持 SVG，
  // 这里把 SVG 折叠成携带 LaTeX 源码的空节点，交给阅读页重新渲染。
  for (final svg in node.querySelectorAll('svg').toList()) {
    final formula = _nearestFormula(svg);
    if (formula == null) continue;
    final marker = dom.Element.tag('span');
    marker.attributes['data-formula'] = formula;
    svg.replaceWith(marker);
    // 公式源码已迁移到 marker，清掉外层副本，避免重复渲染
    for (
      dom.Node? parent = marker.parent;
      parent != null;
      parent = parent.parent
    ) {
      if (parent is dom.Element) parent.attributes.remove('data-formula');
      if (identical(parent, node)) break;
    }
  }

  for (final element in node.querySelectorAll('*')) {
    // 图片懒加载地址迁移到 src（必须在清理 data-* 之前）
    if (element.localName == 'img') {
      final lazy =
          element.attributes['data-src'] ??
          element.attributes['data-original'] ??
          element.attributes['data-actualsrc'] ??
          element.attributes['data-echo'];
      if (lazy != null && lazy.trim().isNotEmpty) {
        element.attributes['src'] = lazy.trim();
      }
      element.attributes.remove('srcset');
      element.attributes.remove('width');
      element.attributes.remove('height');
      element.attributes.remove('style');
    } else {
      final style = element.attributes['style'];
      if (style != null) {
        final cleaned = _sanitizeStyle(style);
        if (cleaned.isEmpty) {
          element.attributes.remove('style');
        } else {
          element.attributes['style'] = cleaned;
        }
      }
    }

    // 移除 data-* / on* / class / id，显著压缩体积
    // `data-formula` 保留公式的 LaTeX 源码，供阅读页渲染
    final keys = element.attributes.keys.toList();
    for (final key in keys) {
      final name = key.toString().toLowerCase();
      if ((name.startsWith('data-') && name != 'data-formula') ||
          name.startsWith('on')) {
        element.attributes.remove(key);
      }
    }
    element.attributes.remove('class');
    element.attributes.remove('id');
  }
}

/// 向上查找 MathJax 写在祖先节点上的 LaTeX 源码。
String? _nearestFormula(dom.Node node) {
  for (
    dom.Node? current = node.parent;
    current != null;
    current = current.parent
  ) {
    if (current is dom.Element) {
      final formula = current.attributes['data-formula']?.trim();
      if (formula != null && formula.isNotEmpty) return formula;
    }
  }
  return null;
}

/// 过滤内联样式，只保留白名单里的声明。
String _sanitizeStyle(String raw) {
  if (raw.isEmpty) return '';
  final parts = <String>[];
  for (final declaration in raw.split(';')) {
    final index = declaration.indexOf(':');
    if (index <= 0) continue;
    final name = declaration.substring(0, index).trim().toLowerCase();
    final value = declaration.substring(index + 1).trim();
    if (value.isEmpty || value.length > 40) continue;
    if (!_keepStyleProps.contains(name)) continue;
    if (value.contains('url(') || value.contains('expression')) continue;
    parts.add('$name:$value');
  }
  return parts.join(';');
}

String _serialize(dom.Element node, String url) {
  final buffer = StringBuffer();
  for (final child in node.nodes) {
    // 跳过纯空白文本节点，压缩体积
    if (child is dom.Text && child.text.trim().isEmpty) continue;
    buffer.write(_absolutize(child, url));
  }
  return buffer.toString();
}

String _absolutize(dom.Node node, String baseUrl) {
  if (node is dom.Element) {
    final clone = node.clone(true);
    _rewrite(clone, baseUrl);
    return clone.outerHtml;
  }
  return nodeToString(node);
}

void _rewrite(dom.Element element, String baseUrl) {
  for (final img in element.querySelectorAll('img')) {
    final src = img.attributes['src'];
    if (src != null) img.attributes['src'] = resolveUrl(baseUrl, src);
  }
  for (final anchor in element.querySelectorAll('a')) {
    final href = anchor.attributes['href'];
    if (href == null) continue;
    if (href.startsWith('#') || href.startsWith('javascript')) {
      anchor.attributes.remove('href');
    } else {
      anchor.attributes['href'] = resolveUrl(baseUrl, href);
    }
  }
}

String _escape(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
