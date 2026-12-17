import '../../models/models.dart';
import '../../utils/utils.dart';

DateTime? _parseTime(Object? value) {
  final text = value?.toString() ?? '';
  if (text.isEmpty) return null;
  return DateTime.tryParse(text)?.toLocal();
}

String? _optionalText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// 共享空间：若干同步账号共同分享文章的容器。
class SharedSpace {
  const SharedSpace({
    required this.id,
    required this.name,
    this.description = '',
    required this.ownerId,
    this.ownerEmail = '',
    this.createdAt,
  });

  final String id;
  final String name;
  final String description;
  final String ownerId;
  final String ownerEmail;
  final DateTime? createdAt;

  bool isOwner(String? userId) => userId != null && userId == ownerId;

  factory SharedSpace.fromMap(Map<String, dynamic> map) => SharedSpace(
    id: (map['id'] ?? '').toString(),
    name: (map['name'] ?? '').toString(),
    description: (map['description'] ?? '').toString(),
    ownerId: (map['owner_id'] ?? '').toString(),
    ownerEmail: (map['owner_email'] ?? '').toString(),
    createdAt: _parseTime(map['created_at']),
  );
}

/// 共享空间成员（owner 为创建者）。
class SpaceMember {
  const SpaceMember({
    required this.spaceId,
    required this.userId,
    this.email = '',
    this.role = 'member',
    this.joinedAt,
  });

  final String spaceId;
  final String userId;
  final String email;
  final String role;
  final DateTime? joinedAt;

  bool get isOwner => role == 'owner';

  factory SpaceMember.fromMap(Map<String, dynamic> map) => SpaceMember(
    spaceId: (map['space_id'] ?? '').toString(),
    userId: (map['user_id'] ?? '').toString(),
    email: (map['email'] ?? '').toString(),
    role: (map['role'] ?? 'member').toString(),
    joinedAt: _parseTime(map['joined_at']),
  );
}

/// 空间里分享的一篇文章。
class SharedArticle {
  const SharedArticle({
    required this.id,
    required this.spaceId,
    required this.url,
    this.title = '',
    this.summary = '',
    this.author = '',
    this.sourceName = '',
    this.imageUrl,
    this.sharedBy,
    this.sharedByEmail = '',
    this.sharedAt,
  });

  final String id;
  final String spaceId;
  final String url;
  final String title;
  final String summary;
  final String author;
  final String sourceName;
  final String? imageUrl;
  final String? sharedBy;
  final String sharedByEmail;
  final DateTime? sharedAt;

  /// 转成阅读页可用的文档；正文由阅读页按需抓取。
  ReaderDoc toDoc() => ReaderDoc(
    id: url,
    title: title.trim().isEmpty ? hostLabel(url) : title,
    url: url,
    author: author,
    sourceName: sourceName,
    summary: summary,
    imageUrl: imageUrl,
  );

  factory SharedArticle.fromMap(Map<String, dynamic> map) => SharedArticle(
    id: (map['id'] ?? '').toString(),
    spaceId: (map['space_id'] ?? '').toString(),
    url: (map['url'] ?? '').toString(),
    title: (map['title'] ?? '').toString(),
    summary: (map['summary'] ?? '').toString(),
    author: (map['author'] ?? '').toString(),
    sourceName: (map['source_name'] ?? '').toString(),
    imageUrl: _optionalText(map['image_url']),
    sharedBy: _optionalText(map['shared_by']),
    sharedByEmail: (map['shared_by_email'] ?? '').toString(),
    sharedAt: _parseTime(map['shared_at']),
  );
}
