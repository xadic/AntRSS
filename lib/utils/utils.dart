/// 通用工具函数。
library;

/// 规范化用户输入的地址：补全 scheme、去除首尾空白。
String? normalizeUrl(String input) {
  var value = input.trim();
  if (value.isEmpty) return null;
  // 去掉常见包裹字符
  value = value.replaceAll(RegExp(r'^[<\[\("\x27]+|[>\]\)"\x27]+$'), '');
  if (!value.contains('://')) {
    value = 'https://$value';
  }
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) return null;
  return uri.toString();
}

final RegExp _httpUrlPattern = RegExp(
  r'https?://[^\s<>"'
  ']+',
  caseSensitive: false,
);

/// 从文本（纯文本、HTML 片段、`.url` 文件内容）中提取 http(s) 链接。
///
/// 用于拖拽/粘贴场景：浏览器给出的往往是一段带标题或标签的文本。
List<String> extractHttpUrls(String raw) => _httpUrlPattern
    .allMatches(raw)
    .map((match) => match.group(0)!.replaceAll(RegExp(r'[)\]}>.,;，。；）]+$'), ''))
    .where(_isHttpUrl)
    .toList();

/// 规范化并确认目标是 http(s) 链接，非网页地址（如 `file://`）返回 null。
String? normalizeHttpUrl(String input) {
  final normalized = normalizeUrl(input);
  if (normalized == null) return null;
  return _isHttpUrl(normalized) ? normalized : null;
}

bool _isHttpUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return false;
  final scheme = uri.scheme.toLowerCase();
  return scheme == 'http' || scheme == 'https';
}

/// 相对地址转绝对地址。
String resolveUrl(String? base, String? relative) {
  if (relative == null) return '';
  final ref = relative.trim();
  if (ref.isEmpty) return '';
  if (ref.startsWith('data:')) return '';
  if (ref.startsWith('//')) {
    final scheme = Uri.tryParse(base ?? '')?.scheme ?? 'https';
    return '$scheme:$ref';
  }
  final baseUri = Uri.tryParse(base ?? '');
  if (baseUri == null || baseUri.host.isEmpty) return ref;
  try {
    return baseUri.resolveUri(Uri.parse(ref)).toString();
  } catch (_) {
    return ref;
  }
}

/// 主机名 → 用于展示的名称。
String hostLabel(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.replaceFirst('www.', '');
}

/// 相对时间：刚刚 / 5 分钟前 / 3 小时前 / 昨天 / 12-01 / 2025-06-09
String formatRelative(DateTime? time) {
  if (time == null) return '';
  final now = DateTime.now();
  final local = time.toLocal();
  final diff = now.difference(local);
  if (diff.isNegative) return formatDateTime(local);
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24 && now.day == local.day) return '${diff.inHours} 小时前';
  final today = DateTime(now.year, now.month, now.day);
  final that = DateTime(local.year, local.month, local.day);
  final dayDiff = today.difference(that).inDays;
  if (dayDiff == 0) return '今天 ${_two(local.hour)}:${_two(local.minute)}';
  if (dayDiff == 1) return '昨天 ${_two(local.hour)}:${_two(local.minute)}';
  if (dayDiff < 7) return '$dayDiff 天前';
  if (local.year == now.year) return '${_two(local.month)}-${_two(local.day)}';
  return '${local.year}-${_two(local.month)}-${_two(local.day)}';
}

/// 完整时间：2026-12-01 09:30
String formatDateTime(DateTime? time) {
  if (time == null) return '';
  final t = time.toLocal();
  return '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// 折叠连续空白并按长度截断。
String collapseText(String input, {int maxLength = 0}) {
  final text = input.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (maxLength <= 0 || text.length <= maxLength) return text;
  return '${text.substring(0, maxLength)}…';
}
