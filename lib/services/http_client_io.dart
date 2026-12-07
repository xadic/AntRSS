import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'proxy_spec.dart';
import 'socks5_bridge.dart';

/// 桌面端 / Android 端：按需创建带代理的客户端。
///
/// - HTTP/HTTPS 代理：通过 `HttpClient.findProxy` 直接生效；
/// - SOCKS5 代理：`dart:io` 不支持，改为在本地起 HTTP→SOCKS5 转发器。
Future<http.Client> buildHttpClient(String proxy) async {
  final spec = ProxySpec.parse(proxy);
  final inner = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 12);

  if (spec == null) return IOClient(inner);

  if (spec.isSocks5) {
    final bridge = Socks5Bridge(spec);
    try {
      final port = await bridge.start();
      inner.findProxy = (Uri uri) => 'PROXY 127.0.0.1:$port';
    } catch (error) {
      await bridge.dispose();
      rethrow;
    }
    return _BridgedClient(IOClient(inner), bridge);
  }

  inner.findProxy = (Uri uri) => 'PROXY ${spec.authority}';
  return IOClient(inner);
}

/// 关闭时一并释放本地转发器。
class _BridgedClient extends http.BaseClient {
  _BridgedClient(this._inner, this._bridge);

  final http.Client _inner;
  final Socks5Bridge _bridge;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);

  @override
  void close() {
    _inner.close();
    unawaited(_bridge.dispose());
    super.close();
  }
}
