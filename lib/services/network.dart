import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'http_client_stub.dart' if (dart.library.io) 'http_client_io.dart';
import 'proxy_spec.dart';

/// 网络请求异常，message 直接面向用户展示。
class NetException implements Exception {
  NetException(this.message);

  final String message;

  @override
  String toString() => message;
}

class NetResponse {
  NetResponse({
    required this.body,
    required this.url,
    required this.statusCode,
  });

  final String body;
  final String url;
  final int statusCode;
}

/// 统一的 HTTP 抓取服务。
///
/// - [corsProxy]：CORS 代理前缀，浏览器跨域场景使用（Web 端必需）。
/// - [httpProxy]：传输层 HTTP 代理，仅桌面端 / Android 端生效。
class NetworkService {
  NetworkService({
    required String Function() corsProxy,
    String Function()? httpProxy,
  }) : _corsProxyProvider = corsProxy,
       _httpProxyProvider = httpProxy ?? (() => '');

  final String Function() _corsProxyProvider;
  final String Function() _httpProxyProvider;

  http.Client? _client;
  Future<http.Client>? _pending;
  String _clientProxy = '';
  String _pendingProxy = '';

  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/122.0 Safari/537.36 AntRSS/1.0';

  /// 按当前代理设置复用客户端，代理变更时自动重建。
  Future<http.Client> _clientFor(String proxy) async {
    final cached = _client;
    if (cached != null && _clientProxy == proxy) return cached;
    final pending = _pending;
    if (pending != null && _pendingProxy == proxy) return pending;

    _client?.close();
    _client = null;
    _clientProxy = proxy;
    _pendingProxy = proxy;
    final future = buildHttpClient(proxy);
    _pending = future;
    try {
      final client = await future;
      _client = client;
      return client;
    } catch (error) {
      _pendingProxy = '';
      rethrow;
    } finally {
      if (identical(_pending, future)) _pending = null;
    }
  }

  /// 请求文本内容，失败时抛出 [NetException]。
  Future<NetResponse> fetchText(
    String url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 25),
    bool allowProxyFallback = true,
  }) async {
    NetException? lastError;
    final client = await _clientFor(_httpProxyProvider().trim());
    for (final candidate in _candidates(url, allowProxyFallback)) {
      try {
        final response = await client
            .get(
              Uri.parse(candidate),
              headers: {
                'User-Agent': _ua,
                'Accept':
                    'text/html,application/xhtml+xml,application/xml,'
                    'application/rss+xml,application/atom+xml,*/*',
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
                ...?headers,
              },
            )
            .timeout(timeout);
        if (response.statusCode >= 200 && response.statusCode < 300) {
          return NetResponse(
            body: _decode(response),
            url: url,
            statusCode: response.statusCode,
          );
        }
        lastError = NetException('请求失败（HTTP ${response.statusCode}）');
      } on TimeoutException {
        lastError = NetException(_timeoutMessage());
      } catch (error) {
        lastError = NetException(_friendly(error));
      }
    }
    throw lastError ?? NetException('请求失败');
  }

  String _decode(http.Response response) {
    try {
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } catch (_) {
      return latin1.decode(response.bodyBytes, allowInvalid: true);
    }
  }

  /// 依次尝试：CORS 代理（若配置）→ 直连（非 Web 端）。
  List<String> _candidates(String url, bool allowProxyFallback) {
    final proxy = _corsProxyProvider().trim();
    if (proxy.isEmpty) return [url];
    final list = [_applyCorsProxy(proxy, url)];
    if (!kIsWeb && allowProxyFallback) list.add(url);
    return list;
  }

  String _applyCorsProxy(String proxy, String url) {
    if (proxy.contains('{url}')) return proxy.replaceAll('{url}', url);
    return '$proxy${Uri.encodeComponent(url)}';
  }

  /// 超时提示：带上当前代理配置，便于定位「端口/协议不匹配」的问题。
  String _timeoutMessage() {
    final spec = ProxySpec.parse(_httpProxyProvider());
    if (spec != null) {
      return '连接超时：${spec.display} 无响应。请确认代理已启动，且端口与协议类型匹配'
          '（HTTP 与 SOCKS5 端口通常不同）';
    }
    if (_corsProxyProvider().trim().isNotEmpty) {
      return '请求超时：CORS 代理响应过慢或不可用，可换一个代理试试';
    }
    return '请求超时，请检查网络连接';
  }

  String _friendly(Object error) {
    final raw = error.toString();
    if (kIsWeb) {
      return '跨域请求被浏览器拦截（CORS）。请在「设置 → 网络」中配置 CORS 代理后重试。';
    }
    final spec = ProxySpec.parse(_httpProxyProvider());
    if (raw.contains('SocketException')) {
      if (spec != null) {
        return '无法通过 ${spec.display} 连接，请检查代理是否运行、端口是否正确';
      }
      return '网络不可用，请检查网络连接';
    }
    if (raw.contains('HandshakeException')) {
      return 'TLS 握手失败，该站点证书可能不被信任';
    }
    if (raw.contains('NetException')) {
      return raw.replaceFirst('NetException: ', '');
    }
    return collapse(raw);
  }

  static String collapse(String input) {
    final oneLine = input.replaceAll(RegExp(r'\s+'), ' ');
    return oneLine.length > 160 ? '${oneLine.substring(0, 160)}…' : oneLine;
  }
}
