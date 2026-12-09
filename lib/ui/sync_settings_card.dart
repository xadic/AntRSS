import 'dart:async';

import 'package:flutter/material.dart';

import '../services/store.dart';
import '../services/sync/sync_controller.dart';
import 'dialogs.dart';
import 'widgets/common.dart';

/// 设置页的「账号与同步」区块。
class SyncSettingsSection extends StatefulWidget {
  const SyncSettingsSection({super.key});

  @override
  State<SyncSettingsSection> createState() => _SyncSettingsSectionState();
}

class _SyncSettingsSectionState extends State<SyncSettingsSection> {
  final sync = SyncController.instance;
  final store = AppStore.instance;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _codeController = TextEditingController();

  bool _codeMode = false;
  bool _busy = false;
  bool _obscure = true;
  int _cooldown = 0;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  String get _email => _emailController.text.trim();

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showToast(context, '同步账号已就绪');
    } catch (error) {
      if (mounted) showToast(context, '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _validateEmail() {
    if (_email.isEmpty || !_email.contains('@')) {
      showToast(context, '请输入有效的邮箱地址');
      return false;
    }
    return true;
  }

  bool _validatePassword() {
    if (_passwordController.text.length < 6) {
      showToast(context, '密码至少 6 位');
      return false;
    }
    return true;
  }

  Future<void> _signIn() async {
    if (!_validateEmail() || !_validatePassword()) return;
    await _run(
      () => sync.signInWithPassword(
        email: _email,
        password: _passwordController.text,
      ),
    );
  }

  Future<void> _signUp() async {
    if (!_validateEmail() || !_validatePassword()) return;
    await _run(
      () => sync.signUpWithPassword(
        email: _email,
        password: _passwordController.text,
      ),
    );
  }

  Future<void> _sendCode() async {
    if (_busy || !_validateEmail()) return;
    setState(() => _busy = true);
    try {
      await sync.sendEmailCode(_email);
      if (!mounted) return;
      showToast(context, '验证码已发送，请查收邮件');
      _startCooldown();
    } catch (error) {
      if (mounted) showToast(context, '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyCode() async {
    if (!_validateEmail()) return;
    if (_codeController.text.trim().length < 4) {
      showToast(context, '请输入邮件中的验证码');
      return;
    }
    await _run(
      () => sync.verifyEmailCode(email: _email, code: _codeController.text),
    );
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldown = 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _cooldown -= 1);
      if (_cooldown <= 0) timer.cancel();
    });
  }

  Future<void> _signOut() async {
    final ok = await showConfirmDialog(
      context,
      title: '退出同步账号',
      message: '退出后本机数据仍然保留，只是不再与其他设备同步。',
      confirmText: '退出',
    );
    if (!ok) return;
    await sync.signOut();
    if (mounted) showToast(context, '已退出同步账号');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([sync, store]),
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle(context, '账号与同步'),
            _card(context, _buildBody(context)),
          ],
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!sync.isReady) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (!sync.isConfigured) {
      final error = sync.status == SyncStatus.error ? sync.lastError : null;
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Text('未启用后端同步', style: theme.textTheme.bodyMedium),
              ],
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                  height: 1.6,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '本应用默认只在本机保存数据。若要跨设备同步订阅与阅读进度，'
              '需要在构建时提供 Supabase 地址与公钥：',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                'flutter run --dart-define=SUPABASE_URL=https://xxx.supabase.co\n'
                '  --dart-define=SUPABASE_ANON_KEY=你的公钥',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  height: 1.6,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '后端建表脚本见仓库 supabase/schema.sql。',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    final account = sync.account;
    if (account != null) return _signedIn(context, account.email);
    return _signedOut(context);
  }

  Widget _signedIn(BuildContext context, String email) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = sync.status;
    final String detail;
    if (status == SyncStatus.syncing) {
      detail = '正在同步…';
    } else if (status == SyncStatus.error) {
      detail = '同步失败：${sync.lastError ?? '未知错误'}';
    } else if (sync.lastSyncedAt == null) {
      detail = '已连接，等待首次同步';
    } else {
      detail = '上次同步：${_formatTime(sync.lastSyncedAt!)}';
    }
    final pending = store.pendingChangeCount;
    return Column(
      children: [
        ListTile(
          leading: Icon(
            status == SyncStatus.error
                ? Icons.cloud_off_rounded
                : Icons.cloud_done_rounded,
            color: status == SyncStatus.error ? scheme.error : scheme.primary,
          ),
          title: Text(email.isEmpty ? '已登录' : email),
          subtitle: Text(
            pending > 0 ? '$detail · $pending 项待上传' : detail,
            style: TextStyle(
              color: status == SyncStatus.error
                  ? scheme.error
                  : scheme.onSurfaceVariant,
            ),
          ),
          trailing: TextButton(
            onPressed: sync.isSyncing ? null : sync.syncNow,
            child: const Text('立即同步'),
          ),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '订阅源、已读/星标、收藏与阅读偏好会在设备间同步；'
                  '正文缓存与代理设置只保存在本机。',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              TextButton(
                onPressed: _signOut,
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                child: const Text('退出登录'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _signedOut(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '登录后即可在 Windows、Android 与 Web 之间同步订阅与阅读进度。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: '邮箱',
              prefixIcon: Icon(Icons.alternate_email_rounded, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('密码登录')),
                ButtonSegment(value: true, label: Text('邮箱验证码')),
              ],
              selected: {_codeMode},
              onSelectionChanged: (values) {
                setState(() => _codeMode = values.first);
              },
            ),
          ),
          const SizedBox(height: 8),
          if (_codeMode)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codeController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '验证码',
                      prefixIcon: Icon(Icons.password_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy || _cooldown > 0 ? null : _sendCode,
                  child: Text(_cooldown > 0 ? '${_cooldown}s' : '发送验证码'),
                ),
              ],
            )
          else
            TextField(
              controller: _passwordController,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: '密码',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                isDense: true,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(
                onPressed: _busy ? null : (_codeMode ? _verifyCode : _signIn),
                child: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_codeMode ? '验证并登录' : '登录'),
              ),
              if (!_codeMode) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy ? null : _signUp,
                  child: const Text('注册'),
                ),
              ],
              const Spacer(),
              if (_busy)
                Text(
                  '请稍候…',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (sync.status == SyncStatus.error && sync.lastError != null) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 15,
                  color: scheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    sync.lastError!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.error,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text(
            _codeMode
                ? '验证码会发送到邮箱。若邮件里只有链接、没有数字，'
                      '请在 Supabase 的「Magic Link」邮件模板中加入 {{ .Token }}。'
                : '注册后如提示需要验证邮箱，可直接用「邮箱验证码」登录。',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final sameDay =
        now.year == time.year && now.month == time.month && now.day == time.day;
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    if (sameDay) return '$hh:$mm';
    final mo = time.month.toString().padLeft(2, '0');
    final dd = time.day.toString().padLeft(2, '0');
    return '$mo-$dd $hh:$mm';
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

  Widget _card(BuildContext context, Widget child) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
