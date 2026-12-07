// 极简静态服务器，用于本地预览 build/web 产物。
// 用法：dart run tool/serve.dart [port]
import 'dart:io';

const Map<String, String> _mime = {
  'html': 'text/html; charset=utf-8',
  'js': 'application/javascript; charset=utf-8',
  'mjs': 'application/javascript; charset=utf-8',
  'json': 'application/json; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'wasm': 'application/wasm',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff': 'font/woff',
  'woff2': 'font/woff2',
  'map': 'application/json',
};

Future<void> main(List<String> args) async {
  final port = args.isNotEmpty ? int.parse(args.first) : 8099;
  final root = Directory('build/web').absolute;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln(
    'AntRSS preview: http://127.0.0.1:$port  (root: ${root.path})',
  );
  await for (final request in server) {
    var path = request.uri.path;
    if (path == '/' || path.isEmpty) path = '/index.html';
    final file = File('${root.path}$path');
    try {
      if (await file.exists()) {
        final ext = path.contains('.')
            ? path.split('.').last.toLowerCase()
            : '';
        request.response.headers.contentType = ContentType.parse(
          _mime[ext] ?? 'application/octet-stream',
        );
        request.response.headers.set('cache-control', 'no-store');
        await request.response.addStream(file.openRead());
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('404 $path');
      }
    } catch (error) {
      request.response.statusCode = 500;
      request.response.write('$error');
    }
    await request.response.close();
  }
}
