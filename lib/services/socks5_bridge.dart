import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'network.dart';
import 'proxy_spec.dart';

/// 本地 HTTP 代理，把请求经由 SOCKS5 上游转发出去。
///
/// `dart:io` 的 `HttpClient` 只支持 HTTP 代理（`findProxy` 的 `PROXY` 指令），
/// 因此这里在回环地址上起一个最小 HTTP 代理：
/// - `CONNECT host:port`（HTTPS）→ 建立 SOCKS5 隧道后原样转发字节；
/// - 普通请求（绝对 URI）→ 改写为 origin-form 后转发。
class Socks5Bridge {
  Socks5Bridge(this.upstream);

  final ProxySpec upstream;
  final Set<Socket> _clients = <Socket>{};
  ServerSocket? _server;

  int get port => _server?.port ?? 0;

  Future<int> start() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(
      (Socket client) => unawaited(_serve(client)),
      onError: (Object _) {},
    );
    return server.port;
  }

  Future<void> dispose() async {
    final server = _server;
    _server = null;
    await server?.close();
    for (final client in _clients.toList()) {
      client.destroy();
    }
    _clients.clear();
  }

  Future<void> _serve(Socket client) async {
    _clients.add(client);
    client.setOption(SocketOption.tcpNoDelay, true);
    final reader = _Pump(client, onClosed: () => _clients.remove(client));
    _Pump? tunnel;
    try {
      final head = await reader.readHead();
      if (head == null) {
        client.destroy();
        return;
      }
      final lines = const LineSplitter().convert(head);
      if (lines.isEmpty) {
        await _fail(client, 'HTTP/1.1 400 Bad Request');
        return;
      }
      final requestLine = lines.first.split(' ');
      if (requestLine.length < 3) {
        await _fail(client, 'HTTP/1.1 400 Bad Request');
        return;
      }
      final method = requestLine[0].toUpperCase();
      final targetUri = requestLine[1];
      final version = requestLine[2];

      if (method == 'CONNECT') {
        final authority = _splitAuthority(targetUri, 443);
        if (authority == null) {
          await _fail(client, 'HTTP/1.1 400 Bad Request');
          return;
        }
        tunnel = await _openTunnel(authority.$1, authority.$2);
        client.add(
          latin1.encode('HTTP/1.1 200 Connection Established\r\n\r\n'),
        );
        await client.flush();
      } else {
        final uri = Uri.tryParse(targetUri);
        if (uri == null || uri.host.isEmpty) {
          await _fail(client, 'HTTP/1.1 400 Bad Request');
          return;
        }
        final targetPort = uri.hasPort
            ? uri.port
            : (uri.scheme == 'https' ? 443 : 80);
        tunnel = await _openTunnel(uri.host, targetPort);

        final path = uri.path.isEmpty ? '/' : uri.path;
        final query = uri.hasQuery ? '?${uri.query}' : '';
        final rebuilt = StringBuffer('$method $path$query $version\r\n');
        for (final line in lines.skip(1)) {
          if (line.trim().isEmpty) continue;
          final lower = line.toLowerCase();
          // 代理专用头不属于源站；连接头统一改成 close，
          // 避免同一连接上的后续请求仍是「绝对 URI」形式。
          if (lower.startsWith('proxy-connection:') ||
              lower.startsWith('proxy-authorization:') ||
              lower.startsWith('connection:') ||
              lower.startsWith('keep-alive:')) {
            continue;
          }
          rebuilt.write('$line\r\n');
        }
        rebuilt.write('Connection: close\r\n\r\n');
        tunnel.socket.add(latin1.encode(rebuilt.toString()));
        await tunnel.socket.flush();
      }

      reader.pipeTo(tunnel.socket);
      tunnel.pipeTo(client);
    } catch (_) {
      _clients.remove(client);
      try {
        client.destroy();
      } catch (_) {}
      tunnel?.socket.destroy();
    }
  }

  Future<void> _fail(Socket client, String status) async {
    try {
      client.add(
        latin1.encode(
          '$status\r\nConnection: close\r\nContent-Length: 0\r\n\r\n',
        ),
      );
      await client.flush();
    } catch (_) {}
    try {
      client.destroy();
    } catch (_) {}
  }

  (String, int)? _splitAuthority(String value, int defaultPort) {
    if (value.startsWith('[')) {
      final close = value.indexOf(']');
      if (close < 0) return null;
      final host = value.substring(1, close);
      final tail = value.substring(close + 1);
      final port = tail.startsWith(':')
          ? int.tryParse(tail.substring(1))
          : defaultPort;
      return port == null ? null : (host, port);
    }
    final colon = value.lastIndexOf(':');
    if (colon <= 0) return (value, defaultPort);
    final port = int.tryParse(value.substring(colon + 1));
    if (port == null) return null;
    return (value.substring(0, colon), port);
  }

  Future<_Pump> _openTunnel(String host, int targetPort) async {
    final socket = await Socket.connect(
      upstream.host,
      upstream.port,
      timeout: const Duration(seconds: 15),
    );
    socket.setOption(SocketOption.tcpNoDelay, true);
    final pump = _Pump(socket);
    try {
      await _handshake(pump, host, targetPort);
    } catch (_) {
      socket.destroy();
      rethrow;
    }
    return pump;
  }

  /// SOCKS5 握手（RFC 1928 + RFC 1929 认证）。
  Future<void> _handshake(_Pump pump, String host, int targetPort) async {
    final socket = pump.socket;
    final methods = <int>[0x00];
    if (upstream.hasAuth) methods.add(0x02);
    socket.add(<int>[0x05, methods.length, ...methods]);
    await socket.flush();

    final greeting = await pump.read(2);
    if (greeting[0] != 0x05) throw NetException('该端口不是 SOCKS5 代理');
    final method = greeting[1];
    if (method == 0xFF) {
      throw NetException(
        'SOCKS5 代理拒绝了认证方式（若需要账号密码请使用 socks5://user:pass@host:port）',
      );
    }
    if (method == 0x02) {
      final user = utf8.encode(upstream.username ?? '');
      final pass = utf8.encode(upstream.password ?? '');
      if (user.length > 255 || pass.length > 255) {
        throw NetException('SOCKS5 用户名或密码过长');
      }
      socket.add(<int>[0x01, user.length, ...user, pass.length, ...pass]);
      await socket.flush();
      final auth = await pump.read(2);
      if (auth[1] != 0x00) throw NetException('SOCKS5 用户名或密码错误');
    } else if (method != 0x00) {
      throw NetException('SOCKS5 代理要求不支持的认证方式');
    }

    final hostBytes = utf8.encode(host);
    if (hostBytes.isEmpty || hostBytes.length > 255) {
      throw NetException('目标域名无效');
    }
    socket.add(<int>[
      0x05,
      0x01,
      0x00,
      0x03,
      hostBytes.length,
      ...hostBytes,
      (targetPort >> 8) & 0xFF,
      targetPort & 0xFF,
    ]);
    await socket.flush();

    final reply = await pump.read(4);
    if (reply[0] != 0x05) throw NetException('SOCKS5 代理响应异常');
    if (reply[1] != 0x00) throw NetException(_replyMessage(reply[1]));

    switch (reply[3]) {
      case 0x01:
        await pump.read(4);
      case 0x04:
        await pump.read(16);
      case 0x03:
        final length = (await pump.read(1)).first;
        await pump.read(length);
      default:
        throw NetException('SOCKS5 代理返回未知地址类型');
    }
    await pump.read(2);
  }

  String _replyMessage(int code) {
    switch (code) {
      case 0x01:
        return 'SOCKS5 代理内部错误';
      case 0x02:
        return 'SOCKS5 代理规则不允许该连接';
      case 0x03:
        return 'SOCKS5 代理网络不可达';
      case 0x04:
        return 'SOCKS5 代理无法连接目标主机';
      case 0x05:
        return 'SOCKS5 代理连接目标被拒绝';
      case 0x06:
        return 'SOCKS5 代理连接目标超时';
      case 0x07:
        return 'SOCKS5 代理不支持该命令';
      case 0x08:
        return 'SOCKS5 代理不支持该地址类型';
      default:
        return 'SOCKS5 代理连接失败（错误码 $code）';
    }
  }
}

/// 把 Socket 的读取切换成「先精确读 N 字节，再整体转发」。
class _Pump {
  _Pump(this.socket, {this.onClosed}) {
    _subscription = socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );
  }

  final Socket socket;
  final void Function()? onClosed;
  late final StreamSubscription<Uint8List> _subscription;

  final List<int> _buffer = <int>[];
  Completer<void>? _signal;
  Socket? _sink;
  Object? _error;
  bool _closed = false;

  void _onData(Uint8List data) {
    final sink = _sink;
    if (sink != null) {
      try {
        sink.add(data);
      } catch (_) {
        socket.destroy();
      }
      return;
    }
    _buffer.addAll(data);
    _wake();
  }

  void _onError(Object error, StackTrace stackTrace) {
    _error = error;
    _wake();
    _sink?.destroy();
  }

  void _onDone() {
    _closed = true;
    _wake();
    _sink?.destroy();
    onClosed?.call();
  }

  void _wake() {
    final signal = _signal;
    _signal = null;
    signal?.complete();
  }

  Future<void> _wait(int milliseconds) async {
    final signal = Completer<void>();
    _signal = signal;
    await signal.future.timeout(
      Duration(milliseconds: milliseconds),
      onTimeout: () {},
    );
  }

  Future<List<int>> read(int count, {int timeoutMs = 15000}) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (_buffer.length < count) {
      if (_error != null) throw NetException('SOCKS5 代理连接异常：$_error');
      if (_closed) throw NetException('SOCKS5 代理提前关闭了连接');
      final remaining = deadline.difference(DateTime.now()).inMilliseconds;
      if (remaining <= 0) throw NetException('SOCKS5 代理响应超时');
      await _wait(remaining);
    }
    final result = _buffer.sublist(0, count);
    _buffer.removeRange(0, count);
    return result;
  }

  /// 读取到空行为止，返回请求头文本（不含结束标记）。
  Future<String?> readHead({
    int timeoutMs = 15000,
    int maxBytes = 32768,
  }) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (true) {
      for (var i = 0; i + 3 < _buffer.length; i++) {
        if (_buffer[i] == 13 &&
            _buffer[i + 1] == 10 &&
            _buffer[i + 2] == 13 &&
            _buffer[i + 3] == 10) {
          final head = latin1.decode(_buffer.sublist(0, i));
          _buffer.removeRange(0, i + 4);
          return head;
        }
      }
      if (_buffer.length > maxBytes) {
        throw NetException('请求头过大');
      }
      if (_error != null) throw NetException('读取请求失败：$_error');
      if (_closed) return null;
      final remaining = deadline.difference(DateTime.now()).inMilliseconds;
      if (remaining <= 0) throw NetException('读取请求超时');
      await _wait(remaining);
    }
  }

  /// 之后的字节直接转发到 [target]，并先吐出已缓冲的残留数据。
  void pipeTo(Socket target) {
    _sink = target;
    if (_buffer.isNotEmpty) {
      try {
        target.add(Uint8List.fromList(_buffer));
      } catch (_) {}
      _buffer.clear();
    }
    if (_closed) target.destroy();
  }

  Future<void> cancel() async {
    await _subscription.cancel();
  }
}
