/// 版本号解析与比较。
library;

/// 把版本号拆成整数序列：`v1.2.3+4` → `[1, 2, 3]`。
///
/// 忽略 `v` 前缀、构建号（`+` 之后）与预发布标记（`-` 之后），
/// 非数字段按 0 处理（如 `1.2.x` → `[1, 2, 0]`）。
List<int> parseVersionParts(String version) {
  var core = version.trim();
  if (core.startsWith('v') || core.startsWith('V')) core = core.substring(1);
  final cut = core.indexOf(RegExp(r'[+-]'));
  if (cut >= 0) core = core.substring(0, cut);
  return core.split('.').map((part) => int.tryParse(part) ?? 0).toList();
}

bool _isPreRelease(String version) => version.contains('-');

/// 比较两个版本号：`a` 更新返回 1，相同返回 0，更旧返回 -1。
int compareVersions(String a, String b) {
  final left = parseVersionParts(a);
  final right = parseVersionParts(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final x = i < left.length ? left[i] : 0;
    final y = i < right.length ? right[i] : 0;
    if (x != y) return x > y ? 1 : -1;
  }
  // 数字部分相同：正式版比预发布版新（1.0.0 > 1.0.0-beta）
  final leftPre = _isPreRelease(a);
  final rightPre = _isPreRelease(b);
  if (leftPre == rightPre) return 0;
  return leftPre ? -1 : 1;
}

/// [latest] 是否比 [current] 新。
bool isNewerVersion(String latest, String current) =>
    compareVersions(latest, current) > 0;
