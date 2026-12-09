import 'package:antrss/models/models.dart';
import 'package:antrss/services/store.dart';
import 'package:antrss/services/sync/sync_backend.dart';
import 'package:antrss/services/sync/sync_engine.dart';
import 'package:antrss/services/sync/sync_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 内存后端：模拟服务端的 LWW 裁决与单调序号。
class _MemoryBackend implements SyncBackend {
  _MemoryBackend()
    : account = const SyncAccount(userId: 'user-1', email: 'me@example.com');

  @override
  SyncAccount? account;

  @override
  bool get isConfigured => true;

  @override
  bool get isSignedIn => account != null;

  int _seq = 0;
  final Map<String, SyncRow> _rows = {};

  String _id(SyncRow row) => '${row.table}\u0000${row.key}';

  int get rowCount => _rows.length;

  void seed(SyncRow row) {
    _seq += 1;
    _rows[_id(row)] = SyncRow(
      table: row.table,
      key: row.key,
      payload: row.payload,
      updatedAt: row.updatedAt,
      deletedAt: row.deletedAt,
      deviceId: row.deviceId,
      seq: _seq,
    );
  }

  @override
  Future<List<SyncRow>> pull({required int sinceSeq, int limit = 200}) async {
    final list = _rows.values.where((row) => row.seq > sinceSeq).toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    return list.take(limit).toList();
  }

  @override
  Future<void> push(List<SyncRow> rows) async {
    for (final row in rows) {
      final existing = _rows[_id(row)];
      if (existing != null &&
          !remoteRowWins(
            localUpdatedAt: existing.updatedAt,
            localDeviceId: existing.deviceId,
            remoteUpdatedAt: row.updatedAt,
            remoteDeviceId: row.deviceId,
          )) {
        continue;
      }
      _seq += 1;
      _rows[_id(row)] = SyncRow(
        table: row.table,
        key: row.key,
        payload: row.payload,
        updatedAt: row.updatedAt,
        deletedAt: row.deletedAt,
        deviceId: row.deviceId,
        seq: _seq,
      );
    }
  }

  @override
  Future<SyncAccount?> restoreSession() async => account;

  @override
  Future<SyncAccount> signInWithPassword({
    required String email,
    required String password,
  }) async => account!;

  @override
  Future<SyncAccount> signUpWithPassword({
    required String email,
    required String password,
  }) async => account!;

  @override
  Future<void> sendEmailCode(String email) async {}

  @override
  Future<SyncAccount> verifyEmailCode({
    required String email,
    required String code,
  }) async => account!;

  @override
  Future<void> signOut() async {
    account = null;
  }
}

Article _article(String id, String link) => Article(
  id: id,
  sourceId: 'https://example.com/rss.xml',
  sourceName: '示例',
  title: '文章 $id',
  link: link,
);

FeedSource _feed(String id, String title, {int updatedAt = 1000}) => FeedSource(
  id: id,
  title: title,
  url: id,
  addedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt),
  updatedAt: updatedAt,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('规范化微信链接只保留 __biz/mid/idx/sn', () {
    const noisy =
        'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc'
        '&chksm=deadbeef&scene=21#wechat_redirect';
    expect(
      normalizeArticleUrl(noisy),
      'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc',
    );
    expect(
      normalizeArticleUrl('https://example.com/a?x=1'),
      'https://example.com/a?x=1',
    );
    expect(
      articleSyncKey(link: noisy, id: 'feed|$noisy'),
      'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc',
    );
    expect(articleSyncKey(link: '', id: 'feed|empty'), 'feed|empty');
  });

  test('LWW：时间新者胜，同时间比设备 ID', () {
    expect(
      remoteRowWins(
        localUpdatedAt: 10,
        localDeviceId: 'dev_a',
        remoteUpdatedAt: 11,
        remoteDeviceId: 'dev_b',
      ),
      isTrue,
    );
    expect(
      remoteRowWins(
        localUpdatedAt: 11,
        localDeviceId: 'dev_a',
        remoteUpdatedAt: 10,
        remoteDeviceId: 'dev_b',
      ),
      isFalse,
    );
    expect(
      remoteRowWins(
        localUpdatedAt: 10,
        localDeviceId: 'dev_a',
        remoteUpdatedAt: 10,
        remoteDeviceId: 'dev_b',
      ),
      isTrue,
    );
    expect(
      remoteRowWins(
        localUpdatedAt: 10,
        localDeviceId: 'dev_a',
        remoteUpdatedAt: 10,
        remoteDeviceId: 'dev_a',
      ),
      isFalse,
    );
  });

  test('应用远端订阅源与删除墓碑', () async {
    final store = AppStore.forTesting();
    await store.load();

    final feed = _feed('https://example.com/rss.xml', '远端订阅');
    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: feed.toJson(),
        updatedAt: feed.updatedAt,
        deviceId: 'dev_remote',
      ),
    ]);
    expect(store.feeds, hasLength(1));
    expect(store.feedById(feed.id)?.title, '远端订阅');
    expect(store.hasPendingChanges, isFalse);

    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: const {},
        updatedAt: 2000,
        deletedAt: 2000,
        deviceId: 'dev_remote',
      ),
    ]);
    expect(store.feeds, isEmpty);
    expect(store.feedById(feed.id), isNull);
  });

  test('本机较新的订阅源不会被远端旧数据覆盖', () async {
    final store = AppStore.forTesting();
    await store.load();
    store.debugInsertArticle(_article('a1', 'https://example.com/a1'));

    final feed = _feed('https://example.com/rss.xml', '远端旧标题');
    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: feed.toJson(),
        updatedAt: feed.updatedAt,
        deviceId: 'dev_remote',
      ),
    ]);
    store.renameFeed(feed.id, '本机新标题');

    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: feed.toJson(),
        updatedAt: feed.updatedAt,
        deviceId: 'dev_remote',
      ),
    ]);
    expect(store.feedById(feed.id)?.title, '本机新标题');
  });

  test('远端已读状态应用到本机文章', () async {
    final store = AppStore.forTesting();
    await store.load();
    const link = 'https://example.com/post/1';
    store.debugInsertArticle(_article('feed|$link', link));

    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.articleStates,
        key: link,
        payload: const {'articleKey': link, 'isRead': true, 'isStarred': true},
        updatedAt: 500,
        deviceId: 'dev_remote',
      ),
    ]);

    final article = store.articleById('feed|$link')!;
    expect(article.isRead, isTrue);
    expect(article.isStarred, isTrue);

    // 本机后来的操作时间更新，不应被同一条旧记录回滚
    store.setRead(article.id, false);
    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.articleStates,
        key: link,
        payload: const {'articleKey': link, 'isRead': true, 'isStarred': true},
        updatedAt: 500,
        deviceId: 'dev_remote',
      ),
    ]);
    expect(store.articleById(article.id)!.isRead, isFalse);
    expect(store.hasPendingChanges, isTrue);
  });

  test('远端设置只覆盖同步字段，保留本机代理配置', () async {
    final store = AppStore.forTesting();
    await store.load();
    store.updateSettings(
      store.settings.copyWith(corsProxy: 'https://proxy.local/?url='),
    );
    expect(store.settings.corsProxy, 'https://proxy.local/?url=');

    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.settings,
        key: SyncTables.settingsKey,
        payload: const {
          'themeMode': 'dark',
          'readerFontSize': 21.0,
          'maxArticlesPerFeed': 200,
          'refreshOnStart': false,
          'markReadOnOpen': false,
        },
        updatedAt: DateTime.now().millisecondsSinceEpoch + 1000,
        deviceId: 'dev_remote',
      ),
    ]);

    expect(store.settings.themeMode, 'dark');
    expect(store.settings.readerFontSize, 21.0);
    expect(store.settings.maxArticlesPerFeed, 200);
    expect(store.settings.refreshOnStart, isFalse);
    expect(store.settings.markReadOnOpen, isFalse);
    expect(store.settings.corsProxy, 'https://proxy.local/?url=');
  });

  test('待上传的收藏不包含正文缓存', () async {
    final store = AppStore.forTesting();
    await store.load();
    await store.saveBookmark(
      ReaderDoc(
        id: 'https://example.com/bookmark',
        title: '收藏标题',
        url: 'https://example.com/bookmark',
        contentHtml: '<p>本机正文</p>',
      ),
    );

    final rows = store.buildPendingRows();
    final bookmarkRow = rows.firstWhere(
      (row) => row.table == SyncTables.bookmarks,
    );
    expect(bookmarkRow.payload.containsKey('contentHtml'), isFalse);
    expect(bookmarkRow.payload['title'], '收藏标题');
    expect(bookmarkRow.deletedAt, isNull);
  });

  test('同步引擎：上传待同步数据并推进游标', () async {
    final store = AppStore.forTesting();
    await store.load();
    const link = 'https://example.com/sync/1';
    store.debugInsertArticle(_article('feed|$link', link));
    store.setRead('feed|$link', true);

    final backend = _MemoryBackend();
    final engine = SyncEngine(store: store, backend: backend);

    final first = await engine.run();
    expect(first.pushed, greaterThan(0));
    expect(first.pulled, first.pushed);
    expect(store.hasPendingChanges, isFalse);
    expect(store.syncCursor, greaterThan(0));
    expect(store.syncUserId, 'user-1');

    final second = await engine.run();
    expect(second.pushed, 0);
    expect(second.pulled, 0);

    // 另一台设备新增订阅后，本机能增量拉到
    final feed = _feed('https://other.dev/feed.xml', '另一端的订阅', updatedAt: 9000);
    backend.seed(
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: feed.toJson(),
        updatedAt: feed.updatedAt,
        deviceId: 'dev_other',
      ),
    );

    final third = await engine.run();
    expect(third.pulled, 1);
    expect(store.feedById(feed.id)?.title, '另一端的订阅');
  });

  test('远端删除后清理本机残留的待上传标记', () async {
    final store = AppStore.forTesting();
    await store.load();
    final feed = _feed('https://example.com/rss.xml', '将被删除');
    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: feed.toJson(),
        updatedAt: feed.updatedAt,
        deviceId: 'dev_remote',
      ),
    ]);
    // 本机改个名字，产生待上传变更
    store.renameFeed(feed.id, '本机改名');
    expect(store.hasPendingChanges, isTrue);

    // 另一台设备更新的删除墓碑覆盖本机修改
    final later = DateTime.now().millisecondsSinceEpoch + 10000;
    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: const {},
        updatedAt: later,
        deletedAt: later,
        deviceId: 'dev_remote',
      ),
    ]);
    expect(store.feeds, isEmpty);
    expect(store.hasPendingChanges, isFalse);
  });

  test('删除操作以墓碑形式进入待上传队列', () async {
    final store = AppStore.forTesting();
    await store.load();
    final feed = _feed('https://example.com/rss.xml', '待删除');
    store.applyRemoteRows([
      SyncRow(
        table: SyncTables.feeds,
        key: feed.id,
        payload: feed.toJson(),
        updatedAt: feed.updatedAt,
        deviceId: 'dev_remote',
      ),
    ]);

    store.removeFeed(feed.id);
    expect(store.feeds, isEmpty);

    final row = store.buildPendingRows().firstWhere(
      (item) => item.table == SyncTables.feeds,
    );
    expect(row.deletedAt, isNotNull);
    expect(row.payload.keys, containsAll(['id', 'url']));
    expect(row.payload.containsKey('title'), isFalse);
  });
}
