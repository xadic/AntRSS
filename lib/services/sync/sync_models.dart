import '../../models/models.dart';

/// 同步表的名称。服务端 `sync_rows.table_name` 与之一一对应。
abstract final class SyncTables {
  static const String feeds = 'feeds';
  static const String articleStates = 'article_states';
  static const String bookmarks = 'bookmarks';
  static const String categories = 'categories';
  static const String settings = 'settings';

  /// 设置是单行数据，用固定 key。
  static const String settingsKey = 'app';

  static const List<String> all = [
    feeds,
    articleStates,
    bookmarks,
    categories,
    settings,
  ];
}

/// 一次同步传输的行。
///
/// `payload` 只包含需要跨端共享的字段（例如收藏不含正文、订阅源不含抓取状态）。
class SyncRow {
  const SyncRow({
    required this.table,
    required this.key,
    required this.payload,
    required this.updatedAt,
    required this.deviceId,
    this.deletedAt,
    this.seq = 0,
  });

  final String table;
  final String key;
  final Map<String, dynamic> payload;

  /// 最后修改时间（毫秒时间戳）。
  final int updatedAt;

  /// 删除墓碑时间；非空表示这条数据已被删除。
  final int? deletedAt;
  final String deviceId;

  /// 服务端单调递增序号，客户端用它作为增量拉取的游标。
  final int seq;

  bool get isDeleted => deletedAt != null;

  Map<String, dynamic> toWire() => {
    'table_name': table,
    'row_key': key,
    'payload': payload,
    'updated_at': updatedAt,
    'deleted_at': deletedAt,
    'device_id': deviceId,
  };

  factory SyncRow.fromWire(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return SyncRow(
      table: (json['table_name'] as String?) ?? '',
      key: (json['row_key'] as String?) ?? '',
      payload: rawPayload is Map
          ? rawPayload.map((k, v) => MapEntry('$k', v))
          : <String, dynamic>{},
      updatedAt: _asInt(json['updated_at']),
      deletedAt: json['deleted_at'] == null ? null : _asInt(json['deleted_at']),
      deviceId: (json['device_id'] as String?) ?? '',
      seq: _asInt(json['seq']),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

/// 冲突裁决：更新时间大者胜；时间相同则比较设备 ID（字典序大者胜），
/// 保证多端最终收敛到同一结果。
bool remoteRowWins({
  required int localUpdatedAt,
  required String localDeviceId,
  required int remoteUpdatedAt,
  required String remoteDeviceId,
}) {
  if (remoteUpdatedAt != localUpdatedAt) {
    return remoteUpdatedAt > localUpdatedAt;
  }
  return remoteDeviceId.compareTo(localDeviceId) > 0;
}

/// 参与同步的设置字段。代理、正文缓存等只属于本机的配置不在此列。
const List<String> syncedSettingKeys = [
  'themeMode',
  'readerFontSize',
  'maxArticlesPerFeed',
  'refreshOnStart',
  'markReadOnOpen',
];

Map<String, dynamic> syncedSettingsPayload(AppSettings settings) => {
  'themeMode': settings.themeMode,
  'readerFontSize': settings.readerFontSize,
  'maxArticlesPerFeed': settings.maxArticlesPerFeed,
  'refreshOnStart': settings.refreshOnStart,
  'markReadOnOpen': settings.markReadOnOpen,
};

/// 把远端设置合并进本地设置，保留本地专属字段（代理等）。
AppSettings applySyncedSettings(
  AppSettings local,
  Map<String, dynamic> payload,
) {
  final theme = payload['themeMode'];
  final fontSize = payload['readerFontSize'];
  final maxArticles = payload['maxArticlesPerFeed'];
  final refreshOnStart = payload['refreshOnStart'];
  final markReadOnOpen = payload['markReadOnOpen'];
  return local.copyWith(
    themeMode: theme is String && theme.isNotEmpty ? theme : null,
    readerFontSize: fontSize is num ? fontSize.toDouble() : null,
    maxArticlesPerFeed: maxArticles is num ? maxArticles.toInt() : null,
    refreshOnStart: refreshOnStart is bool ? refreshOnStart : null,
    markReadOnOpen: markReadOnOpen is bool ? markReadOnOpen : null,
  );
}

/// 已登录的同步账号。
class SyncAccount {
  const SyncAccount({required this.userId, required this.email});

  final String userId;
  final String email;
}

/// 同步相关错误，`message` 可直接展示给用户。
class SyncException implements Exception {
  const SyncException(this.message);

  final String message;

  @override
  String toString() => message;
}
