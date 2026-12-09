import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_info.dart';
import '../services/proxy_spec.dart';
import '../services/store.dart';
import '../services/update_service.dart';
import 'dialogs.dart';
import 'sync_settings_card.dart';
import 'update_dialog.dart';
import 'widgets/common.dart';

/// 设置页。
class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  final store = AppStore.instance;
  late final TextEditingController _proxyController;
  late final TextEditingController _httpProxyController;
  late final TextEditingController _updateController;

  /// null 表示不使用代理。
  ProxyKind? _proxyKind;
  bool _httpTesting = false;
  bool _httpOk = false;
  String? _httpResult;
  bool _corsTesting = false;
  bool _corsOk = false;
  String? _corsResult;
  bool _updateChecking = false;
  bool _updateOk = false;
  String? _updateStatus;

  @override
  void initState() {
    super.initState();
    _proxyController = TextEditingController(text: store.settings.corsProxy);
    _updateController = TextEditingController(
      text: store.settings.updateManifestUrl,
    );
    final saved = store.settings.httpProxy.trim();
    final spec = ProxySpec.parse(saved);
    _proxyKind = spec?.kind;
    _httpProxyController = TextEditingController(
      text: spec?.authority ?? saved,
    );
  }

  @override
  void dispose() {
    _proxyController.dispose();
    _httpProxyController.dispose();
    _updateController.dispose();
    super.dispose();
  }

  /// 由「类型 + 地址」拼出存储字符串。
  String _composeProxy() {
    final kind = _proxyKind;
    if (kind == null) return '';
    final address = _httpProxyController.text.trim();
    if (address.isEmpty) return '';
    if (address.contains('://')) return address;
    return '${kind == ProxyKind.socks5 ? 'socks5' : 'http'}://$address';
  }

  bool _saveProxy({bool notify = true}) {
    final value = _composeProxy();
    if (value.isNotEmpty && ProxySpec.parse(value) == null) {
      showToast(context, '代理地址格式不正确，示例：127.0.0.1:7890');
      return false;
    }
    store.setHttpProxy(value);
    if (notify) {
      showToast(context, value.isEmpty ? '已关闭代理' : '代理设置已保存');
    }
    return true;
  }

  Widget _buildKindSelector(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<ProxyKind?>(
          value: _proxyKind,
          isDense: true,
          borderRadius: BorderRadius.circular(12),
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
          items: const [
            DropdownMenuItem<ProxyKind?>(value: null, child: Text('不使用')),
            DropdownMenuItem<ProxyKind?>(
              value: ProxyKind.http,
              child: Text('HTTP'),
            ),
            DropdownMenuItem<ProxyKind?>(
              value: ProxyKind.socks5,
              child: Text('SOCKS5'),
            ),
          ],
          onChanged: (value) => setState(() => _proxyKind = value),
        ),
      ),
    );
  }

  /// 测试代理（保存后再测试，确保测试的就是当前配置）。
  Future<void> _testHttpProxy() async {
    if (!_saveProxy(notify: false)) return;
    setState(() {
      _httpTesting = true;
      _httpResult = null;
    });
    try {
      final message = await store.testConnectivity();
      if (!mounted) return;
      setState(() {
        _httpTesting = false;
        _httpOk = true;
        _httpResult = message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _httpTesting = false;
        _httpOk = false;
        _httpResult = '$error';
      });
    }
  }

  /// 测试 CORS 代理前缀。
  Future<void> _testCorsProxy() async {
    store.setCorsProxy(_proxyController.text);
    setState(() {
      _corsTesting = true;
      _corsResult = null;
    });
    try {
      final message = await store.testConnectivity();
      if (!mounted) return;
      setState(() {
        _corsTesting = false;
        _corsOk = true;
        _corsResult = message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _corsTesting = false;
        _corsOk = false;
        _corsResult = '$error';
      });
    }
  }

  /// 保存更新源地址（留空使用默认地址）。
  void _saveUpdateUrl() {
    final value = _updateController.text.trim();
    store.updateSettings(store.settings.copyWith(updateManifestUrl: value));
    showToast(context, value.isEmpty ? '已恢复默认更新源' : '更新源已保存');
  }

  /// 手动检查更新；有新版时弹出更新对话框。
  Future<void> _checkUpdates() async {
    if (_updateChecking) return;
    store.updateSettings(
      store.settings.copyWith(
        updateManifestUrl: _updateController.text.trim(),
      ),
    );
    setState(() {
      _updateChecking = true;
      _updateStatus = null;
      _updateOk = false;
    });
    final result = await UpdateService.instance.check();
    if (!mounted) return;
    setState(() {
      _updateChecking = false;
      if (!result.ok) {
        _updateOk = false;
        _updateStatus = result.error;
      } else if (result.hasUpdate) {
        _updateOk = true;
        _updateStatus = '发现新版本 ${result.info?.version ?? ''}';
      } else {
        _updateOk = true;
        _updateStatus = '已是最新版本（$appVersion）';
      }
    });
    if (result.ok && result.hasUpdate) {
      await showUpdateDialog(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = store.settings;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(title: const Text('设置')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              _sectionTitle(context, '外观'),
              _card(
                context,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.palette_outlined, size: 18),
                        const SizedBox(width: 10),
                        Text('主题模式', style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 'system', label: Text('跟随系统')),
                          ButtonSegment(value: 'light', label: Text('浅色')),
                          ButtonSegment(value: 'dark', label: Text('深色')),
                        ],
                        selected: {settings.themeMode},
                        onSelectionChanged: (values) {
                          store.updateSettings(
                            settings.copyWith(themeMode: values.first),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _sectionTitle(context, '阅读'),
              _card(
                context,
                children: [
                  _sliderTile(
                    context,
                    icon: Icons.format_size_rounded,
                    title: '正文字号',
                    value: settings.readerFontSize,
                    min: 13,
                    max: 26,
                    divisions: 13,
                    label: '${settings.readerFontSize.round()} px',
                    onChanged: (value) {
                      store.updateSettings(
                        settings.copyWith(readerFontSize: value),
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  SwitchListTile(
                    value: settings.markReadOnOpen,
                    onChanged: (value) => store.updateSettings(
                      settings.copyWith(markReadOnOpen: value),
                    ),
                    secondary: const Icon(Icons.visibility_outlined, size: 20),
                    title: const Text('打开文章后自动标记为已读'),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  SwitchListTile(
                    value: settings.refreshOnStart,
                    onChanged: (value) => store.updateSettings(
                      settings.copyWith(refreshOnStart: value),
                    ),
                    secondary: const Icon(Icons.sync_rounded, size: 20),
                    title: const Text('启动时自动刷新订阅'),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  _sliderTile(
                    context,
                    icon: Icons.layers_outlined,
                    title: '每个订阅最多保留文章',
                    value: settings.maxArticlesPerFeed.toDouble(),
                    min: 50,
                    max: 300,
                    divisions: 25,
                    label: '${settings.maxArticlesPerFeed} 篇',
                    onChanged: (value) {
                      store.updateSettings(
                        settings.copyWith(maxArticlesPerFeed: value.round()),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const SyncSettingsSection(),
              const SizedBox(height: 18),
              _sectionTitle(context, '代理服务器'),
              _card(
                context,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.settings_ethernet_rounded,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'HTTP / SOCKS5',
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                kIsWeb ? 'Web 端无效' : '桌面 / Android',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '抓取订阅与正文时使用的代理。选择 HTTP 或 SOCKS5 后填写 host:port'
                          '（如 127.0.0.1:7890），需要账号密码时写 user:pass@host:port。'
                          '选择「不使用」即直连。Web 端由浏览器接管网络，此项不生效，'
                          '请使用下方 CORS 代理。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: Row(
                      children: [
                        _buildKindSelector(context),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _httpProxyController,
                            enabled: _proxyKind != null,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              hintText: '127.0.0.1:7890',
                              prefixIcon: Icon(
                                Icons.vpn_lock_rounded,
                                size: 18,
                              ),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _saveProxy,
                          child: const Text('保存'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _httpTesting ? null : _testHttpProxy,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                          icon: _httpTesting
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.bolt_rounded, size: 16),
                          label: Text(_httpTesting ? '测试中…' : '测试连接'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ProxyStatus(
                            message: _httpResult,
                            ok: _httpOk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _sectionTitle(context, 'CORS 代理（Web 端）'),
              _card(
                context,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.public_rounded, size: 18),
                            const SizedBox(width: 10),
                            Text('代理前缀', style: theme.textTheme.bodyMedium),
                            if (kIsWeb) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.error.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'Web 端必需',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.error,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '浏览器受同源策略限制，Web 端抓取 RSS 与微信文章必须经过代理。'
                          '支持以 URL 结尾的前缀（自动拼接编码后的地址），'
                          '或使用 {url} 占位符。桌面端与 Android 端请使用上方的 HTTP / SOCKS5 代理。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _proxyController,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              hintText: 'https://api.allorigins.win/raw?url=',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            store.setCorsProxy(_proxyController.text);
                            showToast(context, '代理设置已保存');
                          },
                          child: const Text('保存'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in const [
                          ('AllOrigins', 'https://api.allorigins.win/raw?url='),
                          ('CorsProxy', 'https://corsproxy.io/?url='),
                          ('r.jina.ai', 'https://r.jina.ai/{url}'),
                          ('直连（不使用代理）', ''),
                        ])
                          ActionChip(
                            label: Text(preset.$1),
                            onPressed: () {
                              _proxyController.text = preset.$2;
                              store.setCorsProxy(preset.$2);
                              showToast(context, '已切换到 ${preset.$1}');
                            },
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _corsTesting ? null : _testCorsProxy,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                          icon: _corsTesting
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.bolt_rounded, size: 16),
                          label: Text(_corsTesting ? '测试中…' : '测试连接'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ProxyStatus(
                            message: _corsResult,
                            ok: _corsOk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _sectionTitle(context, '数据'),
              _card(
                context,
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.cleaning_services_outlined,
                      size: 20,
                      color: scheme.error,
                    ),
                    title: Text(
                      '清空所有数据',
                      style: TextStyle(color: scheme.error),
                    ),
                    subtitle: const Text('删除全部订阅源、文章与收藏'),
                    trailing: TextButton(
                      onPressed: () async {
                        final ok = await showConfirmDialog(
                          context,
                          title: '清空所有数据',
                          message: '此操作不可撤销，确定要删除全部本地数据吗？',
                          confirmText: '清空',
                        );
                        if (!ok) return;
                        await store.clearAllData();
                        if (context.mounted) showToast(context, '已清空所有数据');
                      },
                      child: const Text('清空'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _sectionTitle(context, '版本更新'),
              _card(
                context,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.system_update_alt_rounded, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('当前版本', style: theme.textTheme.bodyMedium),
                        ),
                        Text(
                          'v$appVersion',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Text(
                      '更新清单是一个 JSON 文件（version / notes / url），放在自己的站点上即可；'
                      '留空使用默认地址（Web 端为当前站点的 update.json），'
                      'Android 与 Windows 还可用 android / windows 字段单独指定下载地址。'
                      '离线或地址不可用时静默失败，不影响使用。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _updateController,
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: kIsWeb
                                  ? '留空则使用当前站点的 update.json'
                                  : defaultUpdateManifestUrl,
                              prefixIcon: const Icon(
                                Icons.link_rounded,
                                size: 18,
                              ),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _saveUpdateUrl,
                          child: const Text('保存'),
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    value: settings.checkUpdatesOnStart,
                    onChanged: (value) => store.updateSettings(
                      settings.copyWith(checkUpdatesOnStart: value),
                    ),
                    secondary: const Icon(Icons.autorenew_rounded, size: 20),
                    title: const Text('启动时自动检查更新'),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _updateChecking ? null : _checkUpdates,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                          icon: _updateChecking
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded, size: 16),
                          label: Text(_updateChecking ? '检查中…' : '检查更新'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: _updateStatusLine(context)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _sectionTitle(context, '关于'),
              _card(
                context,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const AppLogo(size: 42),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'AntRSS v$appVersion',
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '一个轻量的多平台 RSS 阅读器，支持 Android、Windows 桌面与 Web。'
                                '可粘贴微信公众号文章链接直接阅读，收藏的链接可按自定义分类整理。'
                                '数据默认只保存在本地设备，可在上方「账号与同步」中选择性开启多端同步。',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  height: 1.7,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 更新检查结果提示。
  Widget _updateStatusLine(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = _updateStatus;
    if (text == null) {
      return Text(
        _updateChecking ? '正在读取更新清单…' : '检查更新只读取版本信息，不上传任何数据',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      );
    }
    final color = _updateOk ? const Color(0xFF10B981) : scheme.error;
    return Row(
      children: [
        Icon(
          _updateOk ? Icons.check_circle_rounded : Icons.error_outline_rounded,
          size: 15,
          color: color,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _card(BuildContext context, {required List<Widget> children}) {
    final scheme = Theme.of(context).colorScheme;
    // 用 Material 而不是带背景色的 Container：卡片里的 ListTile 才能正常显示水波纹
    return Material(
      type: MaterialType.card,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget _sliderTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String label,
    required ValueChanged<double> onChanged,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: theme.textTheme.bodyMedium)),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// 代理测试结果提示。
class _ProxyStatus extends StatelessWidget {
  const _ProxyStatus({required this.message, required this.ok});

  final String? message;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = message;
    if (text == null) {
      return Text(
        '点击「测试连接」验证代理是否可用',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      );
    }
    final color = ok ? const Color(0xFF10B981) : scheme.error;
    return Row(
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
          size: 15,
          color: color,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}
