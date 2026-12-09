import '../store.dart';
import 'sync_backend.dart';
import 'sync_models.dart';

/// 同步执行结果，便于界面提示本次同步了什么。
class SyncRunResult {
  const SyncRunResult({
    required this.pushed,
    required this.pulled,
    required this.cursor,
  });

  final int pushed;
  final int pulled;
  final int cursor;

  bool get isEmpty => pushed == 0 && pulled == 0;
}

/// 一次完整同步：先上传本地变更，再按游标增量拉取远端变更。
///
/// 与 UI 和 Supabase 解耦，方便用内存后端做单元测试。
class SyncEngine {
  SyncEngine({required this.store, required this.backend, this.pageSize = 200});

  final AppStore store;
  final SyncBackend backend;
  final int pageSize;

  Future<SyncRunResult> run() async {
    final account = backend.account;
    if (account == null) {
      throw const SyncException('尚未登录');
    }

    // 切换账号后游标失效，需要从头拉取一次
    if (store.syncUserId != account.userId) {
      store.setSyncCursor(0, userId: account.userId);
    }

    final pending = store.buildPendingRows();
    if (pending.isNotEmpty) {
      await backend.push(pending);
      store.clearPendingRows(pending);
    }

    var cursor = store.syncCursor;
    var pulled = 0;
    while (true) {
      final page = await backend.pull(sinceSeq: cursor, limit: pageSize);
      if (page.isEmpty) break;
      store.applyRemoteRows(page);
      for (final row in page) {
        if (row.seq > cursor) cursor = row.seq;
      }
      store.setSyncCursor(cursor, userId: account.userId);
      pulled += page.length;
      if (page.length < pageSize) break;
    }

    return SyncRunResult(
      pushed: pending.length,
      pulled: pulled,
      cursor: cursor,
    );
  }
}
