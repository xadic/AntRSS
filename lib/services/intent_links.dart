import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 接收系统「用其他应用打开」传入的链接（Android 原生端转交）。
///
/// 微信文章在「用其他应用打开」时以 `ACTION_VIEW` 携带链接启动本应用，
/// 原生端通过 `antrss/intents` 通道把链接交回 Dart：冷启动用 `initialLink`
/// 主动拉取，应用已在运行时用 `onLink` 推送。其他平台没有原生实现，
/// 拉取会抛 `MissingPluginException`，这里直接忽略。
class IntentLinks {
  IntentLinks._();

  static final IntentLinks instance = IntentLinks._();

  @visibleForTesting
  static const MethodChannel channel = MethodChannel('antrss/intents');

  final StreamController<String> _controller =
      StreamController<String>.broadcast();

  bool _attached = false;

  /// 外部链接流。订阅者需自行按需去重。
  Stream<String> get links => _controller.stream;

  /// 注册通道并拉取启动链接；重复调用不会重复注册。
  Future<void> attach() async {
    if (_attached) return;
    _attached = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') {
        final link = call.arguments as String?;
        if (link != null && link.trim().isNotEmpty) {
          _controller.add(link.trim());
        }
      }
    });
    try {
      final link = await channel.invokeMethod<String>('initialLink');
      if (link != null && link.trim().isNotEmpty) {
        _controller.add(link.trim());
      }
    } on MissingPluginException {
      // 桌面端 / Web 没有原生实现
    } on PlatformException {
      // 读取失败不影响正常使用
    }
  }
}
