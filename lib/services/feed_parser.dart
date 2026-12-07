import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

import '../utils/utils.dart';
import 'network.dart';

/// 订阅源中的单条条目。
class ParsedItem {
  ParsedItem({
    required this.title,
    required this.link,
    required this.guid,
    this.author = '',
    this.summaryHtml = '',
    this.contentHtml = '',
    this.imageUrl,
    this.publishedAt,
  });

  final String title;
  final String link;
  final String guid;
  final String author;
  final String summaryHtml;
  final String contentHtml;
  final String? imageUrl;
  final DateTime? publishedAt;
}

/// 解析后的订阅源。
class ParsedFeed {
  ParsedFeed({
    required this.title,
    required this.siteUrl,
    this.description = '',
    this.iconUrl,
    this.items = const [],
  });

  final String title;
  final String siteUrl;
  final String description;
  final String? iconUrl;
  final List<ParsedItem> items;
}

/// 判断文本是否像 XML 订阅源。
bool looksLikeFeed(String body) {
  final head = body.trimLeft().toLowerCase();
  return head.startsWith('<?xml') ||
      head.startsWith('<rss') ||
      head.startsWith('<feed') ||
      head.startsWith('<rdf') ||
      head.contains('<rss ') ||
      head.contains('<feed ') ||
      head.contains('<rdf:rdf');
}

/// 解析 RSS 2.0 / Atom / RSS 1.0(RDF) 文本。
ParsedFeed parseFeedXml(String xmlText, String feedUrl) {
  XmlDocument document;
  try {
    document = XmlDocument.parse(xmlText);
  } catch (_) {
    throw NetException('该地址返回的内容不是有效的 RSS / Atom 订阅源');
  }

  final root = document.rootElement;
  final rootName = root.name.local.toLowerCase();

  List<XmlElement> itemElements;
  XmlElement? channel;

  if (rootName == 'rss') {
    channel = _first(root, 'channel');
    itemElements = channel == null ? const [] : _all(channel, 'item');
  } else if (rootName == 'feed') {
    itemElements = _all(root, 'entry');
  } else if (rootName == 'rdf' || rootName.contains('rdf')) {
    channel = _first(root, 'channel');
    itemElements = _all(root, 'item');
  } else {
    throw NetException('无法识别的订阅源格式（仅支持 RSS / Atom）');
  }

  final isAtom = rootName == 'feed';
  final baseUrl = feedUrl;

  final title = _cleanText(
    _firstText(channel ?? root, isAtom ? 'title' : 'title'),
  );

  var siteUrl = isAtom
      ? _atomLink(root)
      : _cleanText(_firstText(channel ?? root, 'link'));
  siteUrl = resolveUrl(baseUrl, siteUrl);
  if (siteUrl.isEmpty) {
    final uri = Uri.tryParse(feedUrl);
    if (uri != null) siteUrl = '${uri.scheme}://${uri.host}';
  }

  final description = _cleanText(
    _firstText(channel ?? root, isAtom ? 'subtitle' : 'description'),
  );

  final iconUrl = _findFeedIcon(channel ?? root, baseUrl);

  final items = <ParsedItem>[];
  for (final element in itemElements) {
    final item = _parseItem(element, baseUrl, isAtom: isAtom);
    if (item != null) items.add(item);
  }

  return ParsedFeed(
    title: title.isEmpty ? hostLabel(feedUrl) : title,
    siteUrl: siteUrl,
    description: collapseText(description, maxLength: 240),
    iconUrl: iconUrl,
    items: items,
  );
}

ParsedItem? _parseItem(
  XmlElement element,
  String baseUrl, {
  required bool isAtom,
}) {
  final rawTitle = _cleanText(_firstText(element, 'title'));

  var link = isAtom
      ? _atomLink(element)
      : _cleanText(_firstText(element, 'link'));
  if (link.isEmpty) {
    final guidElement = element.childElements
        .where((e) => e.name.local.toLowerCase() == 'guid')
        .firstOrNull;
    final guidText = guidElement?.innerText.trim() ?? '';
    if (guidText.startsWith('http')) link = guidText;
  }
  link = resolveUrl(baseUrl, link);

  final guid = _cleanText(
    _firstText(element, 'guid') ?? _firstText(element, 'id') ?? link,
  );

  if (rawTitle.isEmpty && link.isEmpty) return null;

  final contentHtmlRaw =
      _firstText(element, 'encoded') ??
      (isAtom ? _firstText(element, 'content') : null) ??
      '';
  final summaryHtmlRaw =
      _firstText(element, isAtom ? 'summary' : 'description') ?? '';

  final contentHtml = _absolutizeHtml(
    contentHtmlRaw.isNotEmpty ? contentHtmlRaw : summaryHtmlRaw,
    baseUrl,
  );
  final summaryHtml = _absolutizeHtml(
    summaryHtmlRaw.isNotEmpty ? summaryHtmlRaw : contentHtmlRaw,
    baseUrl,
  );

  final author = _cleanText(
    _firstText(element, 'creator') ??
        _firstText(element, 'author') ??
        _firstText(element, 'name') ??
        '',
  );

  final published =
      parseDateString(
        _firstText(element, 'pubDate') ??
            _firstText(element, 'published') ??
            _firstText(element, 'updated') ??
            _firstText(element, 'date') ??
            _firstText(element, 'created') ??
            '',
      ) ??
      DateTime.tryParse(_cleanText(_firstText(element, 'published') ?? ''));

  final imageUrl = _findItemImage(element, contentHtml, baseUrl);

  return ParsedItem(
    title: rawTitle.isEmpty ? '(无标题)' : rawTitle,
    link: link,
    guid: guid,
    author: author,
    summaryHtml: summaryHtml,
    contentHtml: contentHtml,
    imageUrl: imageUrl,
    publishedAt: published,
  );
}

String? _findItemImage(XmlElement element, String contentHtml, String baseUrl) {
  for (final child in element.childElements) {
    final name = child.name.local.toLowerCase();
    if (name == 'enclosure' || name == 'content' || name == 'thumbnail') {
      final type = (child.getAttribute('type') ?? '').toLowerCase();
      final url = child.getAttribute('url') ?? child.getAttribute('href') ?? '';
      if (url.isEmpty) continue;
      if (name == 'enclosure' && type.isNotEmpty && !type.startsWith('image')) {
        continue;
      }
      return resolveUrl(baseUrl, url);
    }
  }
  final match = RegExp(
    r'''<img[^>]+(?:src|data-src)=["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(contentHtml);
  if (match != null) {
    final url = resolveUrl(baseUrl, match.group(1));
    return url.isEmpty ? null : url;
  }
  return null;
}

String? _findFeedIcon(XmlElement element, String baseUrl) {
  for (final child in element.childElements) {
    if (child.name.local.toLowerCase() == 'image') {
      final url = _cleanText(_firstText(child, 'url'));
      if (url.isNotEmpty) return resolveUrl(baseUrl, url);
    }
    if (child.name.local.toLowerCase() == 'icon') {
      final text = child.innerText.trim();
      if (text.isNotEmpty) return resolveUrl(baseUrl, text);
    }
    if (child.name.local.toLowerCase() == 'logo') {
      final text = child.innerText.trim();
      if (text.isNotEmpty) return resolveUrl(baseUrl, text);
    }
  }
  return null;
}

String _atomLink(XmlElement parent) {
  final links = _all(parent, 'link');
  if (links.isEmpty) return '';
  XmlElement? chosen;
  for (final link in links) {
    final rel = (link.getAttribute('rel') ?? 'alternate').toLowerCase();
    if (rel == 'alternate') {
      chosen = link;
      break;
    }
  }
  chosen ??= links.first;
  final href = chosen.getAttribute('href') ?? chosen.innerText.trim();
  return href;
}

List<XmlElement> _all(XmlElement parent, String localName) {
  final target = localName.toLowerCase();
  return parent.childElements
      .where((e) => e.name.local.toLowerCase() == target)
      .toList();
}

XmlElement? _first(XmlElement parent, String localName) {
  final target = localName.toLowerCase();
  return parent.childElements
      .where((e) => e.name.local.toLowerCase() == target)
      .firstOrNull;
}

String? _firstText(XmlElement parent, String localName) {
  final element = _first(parent, localName);
  if (element == null) return null;
  final text = element.innerText.trim();
  return text.isEmpty ? null : text;
}

String _cleanText(String? input) {
  if (input == null) return '';
  var value = input;
  if (value.contains('<')) {
    value = html_parser.parseFragment(value).text ?? value;
  }
  value = _decodeEntities(value);
  return value.trim();
}

String _decodeEntities(String input) {
  if (!input.contains('&')) return input;
  return input
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&hellip;', '…')
      .replaceAll('&mdash;', '—')
      .replaceAll('&ldquo;', '“')
      .replaceAll('&rdquo;', '”');
}

/// 把 HTML 中的相对图片/链接地址转为绝对地址，并处理懒加载图片。
String _absolutizeHtml(String input, String baseUrl) {
  if (input.trim().isEmpty) return '';
  final lower = input.toLowerCase();
  if (!lower.contains('<')) {
    return _decodeEntities(input).trim();
  }
  final fragment = html_parser.parseFragment(input);
  for (final img in fragment.querySelectorAll('img')) {
    final lazy =
        img.attributes['data-src'] ??
        img.attributes['data-original'] ??
        img.attributes['data-actualsrc'] ??
        img.attributes['data-echo'];
    if (lazy != null && lazy.trim().isNotEmpty) {
      img.attributes['src'] = resolveUrl(baseUrl, lazy);
    } else {
      final src = img.attributes['src'];
      if (src != null) img.attributes['src'] = resolveUrl(baseUrl, src);
    }
    img.attributes.remove('data-src');
    img.attributes.remove('srcset');
    img.attributes.remove('class');
  }
  for (final anchor in fragment.querySelectorAll('a')) {
    final href = anchor.attributes['href'];
    if (href != null &&
        !href.startsWith('#') &&
        !href.startsWith('javascript')) {
      anchor.attributes['href'] = resolveUrl(baseUrl, href);
    }
  }
  final buffer = StringBuffer();
  for (final node in fragment.nodes) {
    buffer.write(nodeToString(node));
  }
  return buffer.toString();
}

/// 节点转回 HTML 字符串（文本节点直接取原文）。
String nodeToString(dom.Node node) {
  if (node is dom.Element) return node.outerHtml;
  if (node is dom.Text) return node.text;
  return '';
}

/// HTML → 纯文本
String htmlToPlainText(String html) {
  if (html.trim().isEmpty) return '';
  final document = html_parser.parseFragment(html);
  final text = document.text ?? '';
  return collapseText(_decodeEntities(text));
}

const Map<String, int> _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

/// 兼容 RFC 822 / RFC 1123 / ISO 8601 的时间解析。
DateTime? parseDateString(String? input) {
  if (input == null) return null;
  final text = input.trim();
  if (text.isEmpty) return null;

  final iso = DateTime.tryParse(text);
  if (iso != null) return iso;

  final match = RegExp(
    r'(\d{1,2})\s+([A-Za-z]{3,9})\.?,?\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|GMT|UTC|UT|Z)?',
  ).firstMatch(text);
  if (match != null) {
    final day = int.parse(match.group(1)!);
    final monthName = match.group(2)!.toLowerCase().substring(0, 3);
    final month = _months[monthName];
    var year = int.parse(match.group(3)!);
    if (year < 100) year += year < 70 ? 2000 : 1900;
    if (month != null) {
      final hour = int.parse(match.group(4)!);
      final minute = int.parse(match.group(5)!);
      final second = int.tryParse(match.group(6) ?? '') ?? 0;
      var offset = Duration.zero;
      final zone = match.group(7);
      if (zone != null && (zone.startsWith('+') || zone.startsWith('-'))) {
        final sign = zone.startsWith('-') ? -1 : 1;
        final hours = int.tryParse(zone.substring(1, 3)) ?? 0;
        final minutes = int.tryParse(zone.substring(3, 5)) ?? 0;
        offset = Duration(hours: sign * hours, minutes: sign * minutes);
      }
      return DateTime.utc(
        year,
        month,
        day,
        hour,
        minute,
        second,
      ).subtract(offset).toLocal();
    }
  }

  // 中文时间：2026-12-01 09:30:00 / 2026年12月1日
  final cn = RegExp(
    r'(\d{4})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})\s*日?(?:\s*(\d{1,2}):(\d{2})(?::(\d{2}))?)?',
  ).firstMatch(text);
  if (cn != null) {
    return DateTime(
      int.parse(cn.group(1)!),
      int.parse(cn.group(2)!),
      int.parse(cn.group(3)!),
      int.tryParse(cn.group(4) ?? '') ?? 0,
      int.tryParse(cn.group(5) ?? '') ?? 0,
      int.tryParse(cn.group(6) ?? '') ?? 0,
    );
  }
  return null;
}

/// 从网页 HTML 中发现 RSS / Atom 订阅地址。
List<String> discoverFeedUrls(String html, String pageUrl) {
  final urls = <String>[];
  try {
    final document = html_parser.parse(html);
    for (final link in document.querySelectorAll('link[href]')) {
      final type = (link.attributes['type'] ?? '').toLowerCase();
      final rel = (link.attributes['rel'] ?? '').toLowerCase();
      if (!rel.contains('alternate')) continue;
      if (!(type.contains('rss') ||
          type.contains('atom') ||
          type.contains('xml'))) {
        continue;
      }
      final url = resolveUrl(pageUrl, link.attributes['href']);
      if (url.isNotEmpty && !urls.contains(url)) urls.add(url);
    }
    // 兜底：常见路径的 <a> 链接
    if (urls.isEmpty) {
      for (final anchor in document.querySelectorAll('a[href]')) {
        final href = (anchor.attributes['href'] ?? '').toLowerCase();
        if (href.endsWith('.xml') ||
            href.endsWith('/feed') ||
            href.endsWith('/rss') ||
            href.contains('feed=')) {
          final url = resolveUrl(pageUrl, anchor.attributes['href']);
          if (url.isNotEmpty && !urls.contains(url)) urls.add(url);
        }
      }
    }
  } catch (_) {
    // 忽略解析错误
  }
  return urls;
}

/// 判断 HTML 页面是否为微信文章。
bool isWechatArticleHtml(String html) =>
    html.contains('id="js_content"') ||
    html.contains('rich_media_content') ||
    html.contains('mp.weixin.qq.com');
