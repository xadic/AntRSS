import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, SupabaseClient;

import '../store.dart';
import 'supabase_backend.dart';
import 'sync_backend.dart';
import 'sync_engine.dart';
import 'sync_models.dart';

enum SyncStatus { disabled, signedOut, idle, syncing, error }

/// 同步控制器：管理 Supabase 初始化、登录状态与自动同步。
///
/// 未配置 `SUPABASE_URL` / `SUPABASE_ANON_KEY` 时保持 [SyncStatus.disabled]，
/// 其余功能完全不受影响。
class SyncController extends ChangeNotifier {
  SyncController._(this.store);

  static final SyncController instance = SyncController._(AppStore.instance);

  final AppStore store;

  SyncBackend? _backend;
  SyncStatus _status = SyncStatus.disabled;
  String? _lastError;
  DateTime? _lastSyncedAt;
  bool _initialized = false;
  bool _ready = false;
  Timer? _debounce;
  Timer? _periodic;

  /// 初始化是否已结束（用于区分“还没开始”和“未配置”）。
  bool get isReady => _ready;

  SyncStatus get status => _status;
  String? get lastError => _lastError;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  SyncAccount? get account => _backend?.account;
  bool get isConfigured => _backend != null;
  bool get isSignedIn => _backend?.isSignedIn ?? false;
  bool get isSyncing => _status == SyncStatus.syncing;

  /// 已配置并初始化成功时的 Supabase 客户端（共享空间等功能复用登录会话）；
  /// 未配置时为 null。
  SupabaseClient? get client {
    if (_backend is! SupabaseBackend) return null;
    return Supabase.instance.client;
  }

  /// 只在应用启动时调用一次；未配置后端时静默禁用。
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final backend = await SupabaseBackend.tryCreate();
      if (backend == null) {
        _status = SyncStatus.disabled;
        notifyListeners();
        return;
      }
      _backend = backend;
      final account = await backend.restoreSession();
      _status = account == null ? SyncStatus.signedOut : SyncStatus.idle;
      store.addListener(_onStoreChanged);
      _periodic = Timer.periodic(const Duration(minutes: 5), (_) {
        if (isSignedIn) unawaited(syncNow());
      });
      notifyListeners();
      if (account != null) {
        // 恢复会话后先补传离线期间的修改
        unawaited(syncNow());
      }
    } catch (error) {
      _status = SyncStatus.error;
      _lastError = _describe(error);
      notifyListeners();
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) => _authenticate(
    () =>
        _requireBackend().signInWithPassword(email: email, password: password),
  );

  Future<void> signUpWithPassword({
    required String email,
    required String password,
  }) => _authenticate(
    () =>
        _requireBackend().signUpWithPassword(email: email, password: password),
  );

  Future<void> sendEmailCode(String email) async {
    try {
      await _requireBackend().sendEmailCode(email);
    } catch (error) {
      _lastError = _describe(error);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> verifyEmailCode({required String email, required String code}) =>
      _authenticate(
        () => _requireBackend().verifyEmailCode(email: email, code: code),
      );

  Future<void> signOut() async {
    final backend = _backend;
    if (backend == null) return;
    await backend.signOut();
    _debounce?.cancel();
    _status = SyncStatus.signedOut;
    _lastError = null;
    _lastSyncedAt = null;
    notifyListeners();
  }

  /// 立即同步；已在进行中时直接返回。
  Future<void> syncNow() async {
    final backend = _backend;
    if (backend == null || !backend.isSignedIn) return;
    if (_status == SyncStatus.syncing) return;
    _status = SyncStatus.syncing;
    _lastError = null;
    notifyListeners();
    try {
      await SyncEngine(store: store, backend: backend).run();
      _lastSyncedAt = DateTime.now();
      _status = SyncStatus.idle;
    } catch (error) {
      _status = SyncStatus.error;
      _lastError = _describe(error);
    }
    notifyListeners();
  }

  Future<void> _authenticate(Future<SyncAccount> Function() action) async {
    _lastError = null;
    notifyListeners();
    try {
      final account = await action();
      // 首次登录（或换账号）把本机数据排入上传队列
      if (store.syncUserId != account.userId) {
        store.setSyncCursor(0, userId: account.userId);
      }
      store.markAllForUpload();
      _status = SyncStatus.idle;
      notifyListeners();
      unawaited(syncNow());
    } catch (error) {
      _status = SyncStatus.error;
      _lastError = _describe(error);
      notifyListeners();
      rethrow;
    }
  }

  void _onStoreChanged() {
    if (!isSignedIn || !store.hasPendingChanges) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 4), () {
      unawaited(syncNow());
    });
  }

  SyncBackend _requireBackend() {
    final backend = _backend;
    if (backend == null) {
      throw const SyncException(
        '未配置同步服务，请先填写 SUPABASE_URL 与 SUPABASE_ANON_KEY',
      );
    }
    return backend;
  }

  static String _describe(Object error) {
    if (error is SyncException) return error.message;
    return '$error';
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _periodic?.cancel();
    store.removeListener(_onStoreChanged);
    super.dispose();
  }
}
