import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_backend.dart';
import 'sync_models.dart';

/// Supabase 配置，通过编译期参数注入：
/// `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// 基于 Supabase Auth + Postgres 的同步后端。
///
/// 数据表结构见仓库根目录 `supabase/schema.sql`：客户端只调用
/// `sync_push` / `sync_pull` 两个 RPC，行级 LWW 由服务端裁决。
class SupabaseBackend implements SyncBackend {
  SupabaseBackend._(this._client);

  final SupabaseClient _client;
  SyncAccount? _account;

  static bool _initialized = false;

  /// Web 端把邮件里的回跳地址指回当前站点，避免落到 Supabase 默认的
  /// `http://localhost:3000`。
  ///
  /// 该地址必须出现在 Supabase 的 Redirect URLs 白名单中，否则服务端会
  /// 回退到 Site URL。桌面端与 Android 没有可用的回跳地址，返回 null，
  /// 邮件链接会打开浏览器而不会登录桌面应用，请改用验证码登录。
  static String? get _emailRedirectTo {
    if (!kIsWeb) return null;
    final base = Uri.base;
    if (base.scheme != 'http' && base.scheme != 'https') return null;
    // 保留子路径部署（如 https://example.com/antrss/），去掉查询与 fragment
    return base.replace(fragment: '', query: '').toString();
  }

  /// 配置齐全时初始化 Supabase，否则返回 null（同步功能整体禁用）。
  static Future<SupabaseBackend?> tryCreate() async {
    if (supabaseUrl.trim().isEmpty || supabaseAnonKey.trim().isEmpty) {
      return null;
    }
    if (!_initialized) {
      try {
        await Supabase.initialize(
          url: supabaseUrl.trim(),
          publishableKey: supabaseAnonKey.trim(),
        );
        _initialized = true;
      } catch (error) {
        throw SyncException('初始化 Supabase 失败：${_describe(error)}');
      }
    }
    return SupabaseBackend._(Supabase.instance.client);
  }

  @override
  bool get isConfigured => true;

  @override
  SyncAccount? get account => _account;

  @override
  bool get isSignedIn => _account != null;

  @override
  Future<SyncAccount?> restoreSession() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    _account = SyncAccount(userId: user.id, email: user.email ?? '');
    return _account;
  }

  @override
  Future<SyncAccount> signInWithPassword({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      return _readAccount(response.user);
    } on AuthException catch (error) {
      throw SyncException(_authMessage(error.message));
    }
  }

  @override
  Future<SyncAccount> signUpWithPassword({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: _emailRedirectTo,
      );
      final user = response.user;
      if (user == null) {
        throw const SyncException('注册失败，请稍后重试');
      }
      if (response.session == null) {
        throw const SyncException(
          '注册成功，但账号还需要邮箱验证：请切到「邮箱验证码」获取 6 位验证码登录。'
          '邮件里的确认链接只能点一次、约 1 小时过期；若仍要使用链接，'
          '需在 Supabase 控制台把 Site URL 改成应用地址。',
        );
      }
      return _readAccount(user);
    } on AuthException catch (error) {
      throw SyncException(_authMessage(error.message));
    }
  }

  @override
  Future<void> sendEmailCode(String email) async {
    try {
      await _client.auth.signInWithOtp(
        email: email.trim(),
        emailRedirectTo: _emailRedirectTo,
      );
    } on AuthException catch (error) {
      throw SyncException(_authMessage(error.message));
    }
  }

  @override
  Future<SyncAccount> verifyEmailCode({
    required String email,
    required String code,
  }) async {
    try {
      final response = await _client.auth.verifyOTP(
        type: OtpType.email,
        email: email.trim(),
        token: code.trim(),
      );
      final user = response.user;
      if (user == null) {
        throw const SyncException('验证码校验失败，请重新获取');
      }
      return _readAccount(user);
    } on AuthException catch (error) {
      throw SyncException(_authMessage(error.message));
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on AuthException catch (error) {
      throw SyncException(_authMessage(error.message));
    } finally {
      _account = null;
    }
  }

  @override
  Future<List<SyncRow>> pull({required int sinceSeq, int limit = 200}) async {
    try {
      final result = await _client.rpc(
        'sync_pull',
        params: {'p_since_seq': sinceSeq, 'p_max_rows': limit},
      );
      if (result is! List) return const [];
      return result
          .whereType<Map>()
          .map(
            (item) => SyncRow.fromWire(
              item.map((key, value) => MapEntry('$key', value)),
            ),
          )
          .where((row) => row.table.isNotEmpty && row.key.isNotEmpty)
          .toList();
    } on PostgrestException catch (error) {
      throw SyncException(_postgresMessage(error));
    }
  }

  @override
  Future<void> push(List<SyncRow> rows) async {
    if (rows.isEmpty) return;
    try {
      await _client.rpc(
        'sync_push',
        params: {'p_rows': rows.map((row) => row.toWire()).toList()},
      );
    } on PostgrestException catch (error) {
      throw SyncException(_postgresMessage(error));
    }
  }

  SyncAccount _readAccount(User? user) {
    if (user == null) {
      throw const SyncException('登录失败，未获取到账号信息');
    }
    final account = SyncAccount(userId: user.id, email: user.email ?? '');
    _account = account;
    return account;
  }

  static String _authMessage(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('invalid login credentials')) {
      return '邮箱或密码不正确';
    }
    if (lower.contains('email not confirmed')) {
      return '邮箱尚未验证，请使用邮箱验证码登录';
    }
    if (lower.contains('user already registered')) {
      return '该邮箱已注册，请直接登录';
    }
    if (lower.contains('password should be at least')) {
      return '密码长度至少 6 位';
    }
    if (lower.contains('rate limit') || lower.contains('too many')) {
      return '请求过于频繁，请稍后再试';
    }
    if (lower.contains('invalid email')) {
      return '邮箱格式不正确';
    }
    return message;
  }

  static String _postgresMessage(PostgrestException error) {
    final text = error.message;
    if (text.contains('not authenticated')) {
      return '登录状态已失效，请重新登录';
    }
    if (error.code == 'PGRST202' ||
        text.contains('Could not find the function')) {
      return '后端尚未安装同步函数，请先在 Supabase 执行 supabase/schema.sql';
    }
    return '同步服务出错：$text';
  }

  static String _describe(Object error) {
    if (error is SyncException) return error.message;
    return '$error';
  }
}
