import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:antrss/models/models.dart';
import 'package:antrss/services/article_extractor.dart';
import 'package:antrss/services/feed_parser.dart';
import 'package:antrss/services/network.dart';
import 'package:antrss/services/proxy_spec.dart';
import 'package:antrss/services/socks5_bridge.dart';
import 'package:antrss/utils/utils.dart';
import 'package:flutter_math_fork/tex.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('解析 RSS 2.0 订阅源', () {
    const xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
  <channel>
    <title>测试订阅</title>
    <link>https://example.com</link>
    <description>示例</description>
    <item>
      <title>第一篇</title>
      <link>https://example.com/a</link>
      <pubDate>Tue, 01 Dec 2026 09:30:00 GMT</pubDate>
      <description><![CDATA[<p>你好 <img src="/img/a.png"/></p>]]></description>
    </item>
  </channel>
</rss>
''';
    final feed = parseFeedXml(xml, 'https://example.com/rss.xml');
    expect(feed.title, '测试订阅');
    expect(feed.items, hasLength(1));
    expect(feed.items.first.title, '第一篇');
    expect(feed.items.first.imageUrl, 'https://example.com/img/a.png');
    expect(feed.items.first.publishedAt, isNotNull);
  });

  test('解析 Atom 订阅源', () {
    const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Atom 测试</title>
  <link href="https://example.org/" rel="alternate"/>
  <entry>
    <title>条目一</title>
    <link href="/post/1" rel="alternate"/>
    <id>urn:1</id>
    <updated>2026-11-30T10:00:00Z</updated>
    <content type="html">&lt;p&gt;正文&lt;/p&gt;</content>
  </entry>
</feed>
''';
    final feed = parseFeedXml(xml, 'https://example.org/feed.xml');
    expect(feed.title, 'Atom 测试');
    expect(feed.items.single.link, 'https://example.org/post/1');
  });

  test('相对时间格式化', () {
    expect(formatRelative(DateTime.now()), '刚刚');
    expect(normalizeUrl('example.com/feed'), 'https://example.com/feed');
  });

  test('从拖拽文本中提取文章链接', () {
    expect(extractHttpUrls('https://mp.weixin.qq.com/s/abc'), [
      'https://mp.weixin.qq.com/s/abc',
    ]);
    expect(
      extractHttpUrls('<a href="https://mp.weixin.qq.com/s/x?y=1">标题</a>'),
      ['https://mp.weixin.qq.com/s/x?y=1'],
    );
    expect(
      extractHttpUrls('[InternetShortcut]\nURL=https://mp.weixin.qq.com/s/z\n'),
      contains('https://mp.weixin.qq.com/s/z'),
    );
    // 尾部中文标点需要剔除
    expect(extractHttpUrls('见 https://example.com/a。'), [
      'https://example.com/a',
    ]);
    expect(extractHttpUrls('没有链接的文本'), isEmpty);
    expect(
      normalizeHttpUrl('mp.weixin.qq.com/s/abc'),
      'https://mp.weixin.qq.com/s/abc',
    );
    expect(normalizeHttpUrl('file:///C:/article.url'), isNull);
  });

  test('解析代理地址（HTTP / SOCKS5）', () {
    final http1 = ProxySpec.parse('127.0.0.1:7890');
    expect(http1?.kind, ProxyKind.http);
    expect(http1?.authority, '127.0.0.1:7890');

    final http2 = ProxySpec.parse('http://127.0.0.1:7890/');
    expect(http2?.kind, ProxyKind.http);
    expect(http2?.port, 7890);

    final socks = ProxySpec.parse('socks5://127.0.0.1:7891');
    expect(socks?.kind, ProxyKind.socks5);
    expect(socks?.isSocks5, isTrue);
    expect(socks?.canonical, 'socks5://127.0.0.1:7891');

    final authed = ProxySpec.parse('socks5://user:p%40ss@127.0.0.1:1080');
    expect(authed?.username, 'user');
    expect(authed?.password, 'p@ss');
    expect(authed?.hasAuth, isTrue);

    expect(ProxySpec.parse('socks://127.0.0.1:1080')?.kind, ProxyKind.socks5);
    expect(ProxySpec.parse('127.0.0.1'), isNotNull); // 缺省端口
    expect(ProxySpec.parse('   '), isNull);
    expect(ProxySpec.parse('http://'), isNull);
    expect(ProxySpec.parse('ftp://127.0.0.1:21'), isNull);
  });

  test('微信文章抽取：清理噪音且不丢正文', () {
    final longText = '这是一段用于测试的正文内容，需要足够长才能命中 #js_content 选择器。' * 3;
    final html =
        '''
<html><head><title>测试文章 - 公众号</title>
<meta property="og:title" content="测试文章标题" />
</head><body>
<div class="rich_media_area_primary">
  <h1 id="activity-name">测试文章标题</h1>
  <div class="rich_media_content" id="js_content" style="visibility: hidden;">
    <section style="opacity: 0; margin: 12px; padding: 6px;">
      <p>$longText</p>
    </section>
    <section><img data-src="https://mmbiz.qpic.cn/a.png" data-ratio="0.5" src="data:image/gif;base64,R0lGOD" width="640" /></section>
    <section><iframe class="video_iframe" data-src="https://v.qq.com/x/page/1.html"></iframe></section>
    <section><p>结尾段落内容也需要保留。</p></section>
    <section class="reward_area">赞赏支持</section>
  </div>
</div>
</body></html>
''';
    final article = extractArticle(html, 'https://mp.weixin.qq.com/s/demo');
    expect(article.title, '测试文章标题');
    expect(article.contentHtml, contains('结尾段落内容也需要保留'));
    expect(article.contentHtml, contains('https://mmbiz.qpic.cn/a.png'));
    expect(article.contentHtml, contains('v.qq.com'));
    expect(article.contentHtml, isNot(contains('data-src')));
    expect(article.contentHtml, isNot(contains('data-ratio')));
    expect(article.contentHtml, isNot(contains('opacity')));
    expect(article.contentHtml, isNot(contains('visibility')));
    expect(article.contentHtml, isNot(contains('class=')));
    expect(article.contentHtml, isNot(contains('赞赏支持')));
    expect(article.contentHtml.length, lessThan(html.length));
  });

  test('MathJax 公式折叠为 LaTeX 源码供阅读页渲染', () {
    const body =
        '数学公式常见于矩阵指数与换位子的说明段落中，'
        '这里通过重复文字让正文长度达到可抽取的阈值，避免走摘要分支。'
        '连续文字用于模拟真实文章的行文密度与段落长度，确保抽取结果稳定。';
    final html =
        '''
<html><head><meta property="og:title" content="公式测试"></head><body>
<article>
<p>$body</p>
<p>$body</p>
<p>$body</p>
<p>矩阵指数<span style="cursor:pointer;" data-formula="e^{tX}"><span data-formula="e^{tX}"><svg role="img" focusable="false" aria-hidden="true" style="vertical-align: -0.025ex;" viewBox="0 -846 1373.7 857" xmlns="http://www.w3.org/2000/svg"><g stroke="currentColor" fill="currentColor" transform="matrix(1 0 0 -1 0 0)"><g data-mml-node="math"><g data-mml-node="mi"><path data-c="65" d="M39 168Q39 225 58 272Z"></path></g></g></g></svg></span></span>与换位子<span data-formula="[X,Y]=XY-YX"><svg role="img"><g data-mml-node="math"><path data-c="5B" d="M118 -250Z"></path></g></svg></span>的写法。</p>
</article>
</body></html>
''';
    final article = extractArticle(html, 'https://example.com/math');
    expect(article.contentHtml, contains('data-formula="e^{tX}"'));
    expect(article.contentHtml, contains('data-formula="[X,Y]=XY-YX"'));
    expect(article.contentHtml, isNot(contains('<svg')));
    expect(article.contentHtml, isNot(contains('data-mml-node')));
    expect(article.contentHtml, contains('与换位子'));
    expect(article.contentHtml, contains('的写法'));
  });

  test('常见 LaTeX 公式可被解析', () {
    const formulas = [
      'e^{tX}',
      '[X,Y]=XY-YX',
      r'GL(n,\mathbb C)',
      r'GL(n,\mathbb{C})',
      r'\frac{a}{b}',
      r'\int_0^1 x^2\,\mathrm{d}x',
    ];
    for (final formula in formulas) {
      expect(
        () => TexParser(formula, const TexParserSettings()).parse(),
        returnsNormally,
        reason: formula,
      );
    }
  });

  test('长正文按标签边界安全截断', () {
    final long = '<p>${'A' * 500}</p>' * 100;
    final result = truncateHtml(long, 10000);
    expect(result, contains(truncatedContentMarker));
    final body = result.substring(
      0,
      result.indexOf('<p>$truncatedContentMarker'),
    );
    expect(body.endsWith('>'), isTrue);
    expect(body.length, lessThanOrEqualTo(10000));
    expect(truncateHtml('<p>短内容</p>', 10000), '<p>短内容</p>');
  });

  test('网络服务可直连抓取（桌面链路）', () async {
    final server = await _startHttpServer();
    final service = NetworkService(corsProxy: () => '', httpProxy: () => '');
    final response = await service.fetchText(
      'http://127.0.0.1:${server.port}/feed.xml',
    );
    expect(response.statusCode, 200);
    expect(response.body, contains('<rss'));
    await server.close(force: true);
  });

  test('SOCKS5 代理：CONNECT 隧道可用', () async {
    final target = await _startEchoServer();
    final socks = await _FakeSocks5Server.start();
    final bridge = Socks5Bridge(
      ProxySpec(kind: ProxyKind.socks5, host: '127.0.0.1', port: socks.port),
    );
    final bridgePort = await bridge.start();

    final client = await Socket.connect(
      InternetAddress.loopbackIPv4,
      bridgePort,
    );
    final iterator = StreamIterator<List<int>>(client);
    final buffer = <int>[];

    Future<void> readUntil(String marker) async {
      final needle = latin1.encode(marker);
      while (true) {
        final index = _indexOf(buffer, needle);
        if (index >= 0) {
          buffer.removeRange(0, index + needle.length);
          return;
        }
        if (!await iterator.moveNext()) {
          fail('连接被提前关闭，未读到 $marker');
        }
        buffer.addAll(iterator.current);
      }
    }

    client.add(
      latin1.encode(
        'CONNECT 127.0.0.1:${target.port} HTTP/1.1\r\n'
        'Host: 127.0.0.1\r\n\r\n',
      ),
    );
    await client.flush();
    await readUntil('\r\n\r\n');

    client.add(latin1.encode('ping\n'));
    await client.flush();
    await readUntil('ping');

    client.destroy();
    await bridge.dispose();
    await socks.close();
    await target.close();
  });

  test('SOCKS5 代理：HTTP 请求可经转发器完成', () async {
    final server = await _startHttpServer();
    final socks = await _FakeSocks5Server.start();
    final service = NetworkService(
      corsProxy: () => '',
      httpProxy: () => 'socks5://127.0.0.1:${socks.port}',
    );

    final response = await service.fetchText(
      'http://127.0.0.1:${server.port}/feed.xml',
    );
    expect(response.statusCode, 200);
    expect(response.body, contains('<rss'));

    await server.close(force: true);
    await socks.close();
  });
}

Future<HttpServer> _startHttpServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    request.response.headers.contentType = ContentType.html;
    request.response.write('<rss version="2.0"><channel></channel></rss>');
    await request.response.close();
  });
  return server;
}

Future<ServerSocket> _startEchoServer() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    socket.listen(
      socket.add,
      onDone: socket.destroy,
      onError: (_) => socket.destroy(),
    );
  });
  return server;
}

int _indexOf(List<int> buffer, List<int> needle) {
  for (var i = 0; i + needle.length <= buffer.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (buffer[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  return -1;
}

/// 最小可用的 SOCKS5 服务端（无认证），用于测试。
class _FakeSocks5Server {
  _FakeSocks5Server(this._server);

  final ServerSocket _server;

  int get port => _server.port;

  static Future<_FakeSocks5Server> start() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final instance = _FakeSocks5Server(server);
    server.listen(instance._handle);
    return instance;
  }

  Future<void> close() => _server.close();

  Future<void> _handle(Socket client) async {
    final pump = _TestPump(client);
    try {
      final greeting = await pump.read(2);
      if (greeting[0] != 0x05) {
        client.destroy();
        return;
      }
      await pump.read(greeting[1]);
      client.add(<int>[0x05, 0x00]);
      await client.flush();

      final request = await pump.read(4);
      String host;
      switch (request[3]) {
        case 0x01:
          host = (await pump.read(4)).join('.');
        case 0x03:
          final length = (await pump.read(1)).first;
          host = utf8.decode(await pump.read(length));
        default:
          client.destroy();
          return;
      }
      final portBytes = await pump.read(2);
      final port = portBytes[0] * 256 + portBytes[1];

      final upstream = await Socket.connect(host, port);
      client.add(<int>[0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
      await client.flush();

      pump.pipeTo(upstream);
      upstream.listen(
        client.add,
        onDone: client.destroy,
        onError: (_) => client.destroy(),
      );
    } catch (_) {
      client.destroy();
    }
  }
}

/// 测试用的缓冲读取器。
class _TestPump {
  _TestPump(this._socket) {
    _socket.listen(
      _onData,
      onDone: () {
        _closed = true;
        _wake();
      },
      onError: (_) {
        _closed = true;
        _wake();
      },
    );
  }

  final Socket _socket;
  final List<int> _buffer = <int>[];
  Completer<void>? _signal;
  Socket? _sink;
  bool _closed = false;

  void _onData(Uint8List data) {
    final sink = _sink;
    if (sink != null) {
      sink.add(data);
      return;
    }
    _buffer.addAll(data);
    _wake();
  }

  void _wake() {
    final signal = _signal;
    _signal = null;
    signal?.complete();
  }

  Future<List<int>> read(int count) async {
    while (_buffer.length < count) {
      if (_closed) throw StateError('连接已关闭');
      final signal = Completer<void>();
      _signal = signal;
      await signal.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    }
    final result = _buffer.sublist(0, count);
    _buffer.removeRange(0, count);
    return result;
  }

  void pipeTo(Socket target) {
    _sink = target;
    if (_buffer.isNotEmpty) {
      target.add(Uint8List.fromList(_buffer));
      _buffer.clear();
    }
    if (_closed) target.destroy();
  }
}
