/// 支持的代理协议。
enum ProxyKind { http, socks5 }

/// 解析后的代理配置（纯 Dart，Web 端也可使用）。
///
/// 支持的写法：
/// - `127.0.0.1:7890`、`http://127.0.0.1:7890`
/// - `socks5://127.0.0.1:7890`、`socks5h://`、`socks://`
/// - `socks5://user:pass@127.0.0.1:1080`（RFC 1929 用户名密码认证）
class ProxySpec {
  const ProxySpec({
    required this.kind,
    required this.host,
    required this.port,
    this.username,
    this.password,
  });

  final ProxyKind kind;
  final String host;
  final int port;
  final String? username;
  final String? password;

  bool get isSocks5 => kind == ProxyKind.socks5;
  bool get hasAuth => (username ?? '').isNotEmpty;
  String get authority => '$host:$port';
  String get label => isSocks5 ? 'SOCKS5' : 'HTTP';
  String get scheme => isSocks5 ? 'socks5' : 'http';

  /// 用于界面展示，例如「SOCKS5 代理（127.0.0.1:7890）」。
  String get display => '$label 代理（$authority）';

  /// 规范化的存储字符串。
  String get canonical => '$scheme://$authority';

  /// 解析代理字符串，无法识别时返回 null。
  static ProxySpec? parse(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return null;

    var kind = ProxyKind.http;
    var rest = value;

    final schemeIndex = value.indexOf('://');
    if (schemeIndex > 0) {
      final scheme = value.substring(0, schemeIndex).toLowerCase();
      switch (scheme) {
        case 'http':
        case 'https':
          kind = ProxyKind.http;
        case 'socks5':
        case 'socks5h':
        case 'socks':
          kind = ProxyKind.socks5;
        default:
          return null;
      }
      rest = value.substring(schemeIndex + 3);
    }

    // 去掉路径/查询
    final stop = rest.indexOf(RegExp(r'[/?#]'));
    if (stop >= 0) rest = rest.substring(0, stop);

    // 用户认证信息
    String? username;
    String? password;
    final at = rest.lastIndexOf('@');
    if (at >= 0) {
      final userInfo = rest.substring(0, at);
      rest = rest.substring(at + 1);
      final colon = userInfo.indexOf(':');
      if (colon >= 0) {
        username = Uri.decodeComponent(userInfo.substring(0, colon));
        password = Uri.decodeComponent(userInfo.substring(colon + 1));
      } else {
        username = Uri.decodeComponent(userInfo);
      }
    }

    // host:port（兼容 IPv6 字面量 [::1]:1080）
    String host;
    int? port;
    if (rest.startsWith('[')) {
      final close = rest.indexOf(']');
      if (close < 0) return null;
      host = rest.substring(1, close);
      final tail = rest.substring(close + 1);
      if (tail.startsWith(':')) port = int.tryParse(tail.substring(1));
    } else {
      final colon = rest.lastIndexOf(':');
      if (colon > 0 && !rest.substring(0, colon).contains(':')) {
        host = rest.substring(0, colon);
        port = int.tryParse(rest.substring(colon + 1));
      } else {
        host = rest;
      }
    }

    host = host.trim();
    if (host.isEmpty) return null;
    port ??= kind == ProxyKind.socks5 ? 1080 : 8080;
    if (port <= 0 || port > 65535) return null;

    return ProxySpec(
      kind: kind,
      host: host,
      port: port,
      username: username,
      password: password,
    );
  }
}
