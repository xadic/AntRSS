import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_info.dart';
import '../utils/utils.dart';
import '../utils/version.dart';
import 'store.dart';

/// 更新清单里的一版信息。
class UpdateInfo {
  const UpdateInfo({required this.version, this.notes = '', this.url = ''});

  final String version;
  final String notes;
  final String url;

  /// 更新说明按行拆分，便于在对话框里逐条排版。
  List<String> get noteLines => notes
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

/// 检查更新的结果。[error] 非空表示本次检查失败（离线、地址错误、格式不对等）。
class UpdateCheckResult {
  const UpdateCheckResult({this.info, this.hasUpdate = false, this.error = ''});

  final UpdateInfo? info;
  final bool hasUpdate;
  final String error;

  bool get ok => error.isEmpty;
}

/// 解析更新清单 JSON。
///
/// 必需字段：`version`；可选字段：`notes`（或 `changelog`）、`url`，
/// 以及按平台覆盖的 `android` / `windows` / `web`。
/// 格式不合法或缺少版本号时返回 null。
UpdateInfo? parseUpdateManifest(String body, {String? platformKey}) {
  Object? raw;
  try {
    raw = jsonDecode(body);
  } catch (_) {
    return null;
  }
  if (raw is! Map) return null;
  final version = (raw['version'] ?? '').toString().trim();
  if (version.isEmpty) return null;
  final notes = (raw['notes'] ?? raw['changelog'] ?? '').toString().trim();
  final url = _pickUrl(raw, platformKey).trim();
  return UpdateInfo(version: version, notes: notes, url: url);
}

String _pickUrl(Map raw, String? platformKey) {
  String read(String key) {
    final value = raw[key];
    return value is String ? value.trim() : '';
  }

  final key = platformKey ?? currentPlatformKey;
  if (key.isNotEmpty) {
    final byPlatform = read(key);
    if (byPlatform.isNotEmpty) return byPlatform;
  }
  return read('url');
}

/// 更新清单里当前平台使用的字段名。
String get currentPlatformKey {
  if (kIsWeb) return 'web';
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return 'android';
    case TargetPlatform.windows:
      return 'windows';
    case TargetPlatform.macOS:
      return 'macos';
    case TargetPlatform.linux:
      return 'linux';
    case TargetPlatform.iOS:
      return 'ios';
    case TargetPlatform.fuchsia:
      return '';
  }
}

/// 版本检查：读取更新清单并与 [appVersion] 比较。
///
/// 失败不抛异常，统一放进 [UpdateCheckResult.error]，调用方可以静默忽略。
class UpdateService {
  UpdateService._();

  static final UpdateService instance = UpdateService._();

  Future<UpdateCheckResult> check() async {
    final configured = AppStore.instance.settings.updateManifestUrl.trim();
    // Web 端默认读取当前站点的 update.json，避免跨域；桌面与 Android 用固定地址。
    final fallback = kIsWeb
        ? Uri.base.resolve('update.json').toString()
        : defaultUpdateManifestUrl;
    final target = normalizeUrl(configured.isEmpty ? fallback : configured);
    if (target == null) {
      return const UpdateCheckResult(error: '更新源地址格式不正确');
    }
    final String body;
    try {
      final response = await AppStore.instance.net.fetchText(
        target,
        timeout: const Duration(seconds: 12),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return UpdateCheckResult(
          error: '更新源返回 HTTP ${response.statusCode}',
        );
      }
      body = response.body;
    } catch (error) {
      return UpdateCheckResult(error: '无法访问更新源：$error');
    }
    final info = parseUpdateManifest(body);
    if (info == null) {
      return const UpdateCheckResult(error: '更新源内容无法识别（需要 JSON 与 version 字段）');
    }
    return UpdateCheckResult(
      info: info,
      hasUpdate: isNewerVersion(info.version, appVersion),
    );
  }
}
