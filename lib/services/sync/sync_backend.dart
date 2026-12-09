import 'sync_models.dart';

/// 同步后端接口：Supabase 是默认实现，测试中可替换为内存实现。
abstract class SyncBackend {
  /// 是否已配置服务地址与公钥。未配置时同步功能整体隐藏。
  bool get isConfigured;

  /// 当前登录账号；未登录为 null。
  SyncAccount? get account;

  bool get isSignedIn => account != null;

  /// 尝试恢复上次登录的会话（token 由平台安全存储保存）。
  Future<SyncAccount?> restoreSession();

  Future<SyncAccount> signInWithPassword({
    required String email,
    required String password,
  });

  Future<SyncAccount> signUpWithPassword({
    required String email,
    required String password,
  });

  /// 发送邮箱一次性验证码。
  Future<void> sendEmailCode(String email);

  /// 用邮箱 + 验证码登录。
  Future<SyncAccount> verifyEmailCode({
    required String email,
    required String code,
  });

  Future<void> signOut();

  /// 拉取 `seq > sinceSeq` 的变更，按 seq 升序。
  Future<List<SyncRow>> pull({required int sinceSeq, int limit = 200});

  /// 上传本地变更，服务端按 LWW 规则裁决。
  Future<void> push(List<SyncRow> rows);
}
