import 'dart:io';

import 'package:antrss/app_info.dart';
import 'package:antrss/services/update_service.dart';
import 'package:antrss/utils/version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('版本号比较支持 v 前缀、构建号与预发布', () {
    expect(isNewerVersion('1.0.1', '1.0.0'), isTrue);
    expect(isNewerVersion('1.0.0', '1.0.0'), isFalse);
    expect(isNewerVersion('1.0', '1.0.0'), isFalse);
    expect(isNewerVersion('v1.2.0', '1.1.9'), isTrue);
    expect(isNewerVersion('1.0.0+3', '1.0.0+1'), isFalse);
    expect(isNewerVersion('1.0.0', '1.0.0-beta'), isTrue);
    expect(isNewerVersion('1.0.0-beta', '1.0.0'), isFalse);
    expect(compareVersions('1.2.3', '1.2.10'), lessThan(0));
    expect(compareVersions('1.2.10', '1.2.3'), greaterThan(0));
    expect(parseVersionParts('v2.3.4+9'), [2, 3, 4]);
  });

  test('解析更新清单并按平台取下载地址', () {
    const body =
        '{"version":"1.1.0","notes":"新增 A\\n修复 B","url":"https://x/site",'
        '"android":"https://x/app.apk","windows":"https://x/app.exe"}';

    final android = parseUpdateManifest(body, platformKey: 'android');
    expect(android, isNotNull);
    expect(android!.version, '1.1.0');
    expect(android.url, 'https://x/app.apk');
    expect(android.noteLines, ['新增 A', '修复 B']);

    expect(
      parseUpdateManifest(body, platformKey: 'windows')!.url,
      'https://x/app.exe',
    );
    // 没有对应平台的字段时回退到 url
    expect(parseUpdateManifest(body, platformKey: 'web')!.url, 'https://x/site');

    // 只有 version 也合法，只是没有下载地址
    final minimal = parseUpdateManifest('{"version":"2.0.0"}');
    expect(minimal!.version, '2.0.0');
    expect(minimal.url, isEmpty);

    expect(parseUpdateManifest('not json'), isNull);
    expect(parseUpdateManifest('{"notes":"缺少版本号"}'), isNull);
    expect(parseUpdateManifest('[1,2,3]'), isNull);
  });

  test('appVersion 与 pubspec.yaml 保持一致', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9][^\s+]*)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(match!.group(1), appVersion);
  });
}
