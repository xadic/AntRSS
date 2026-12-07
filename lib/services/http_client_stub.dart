import 'package:http/http.dart' as http;

/// Web 端无法自定义传输层代理（由浏览器接管），直接返回默认客户端。
Future<http.Client> buildHttpClient(String proxy) async => http.Client();
