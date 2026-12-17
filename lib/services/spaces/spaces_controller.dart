import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/models.dart';
import '../../utils/utils.dart';
import '../sync/sync_controller.dart';
import 'space_models.dart';
import 'spaces_backend.dart';
import 'supabase_spaces_backend.dart';

/// 共享空间状态：空间列表、可用性（是否已配置并登录）与读写操作。
///
/// 共享空间依赖 Supabase 同步服务与登录会话；未配置或未登录时整体不可用，
/// 但不会影响离线阅读等其他功能。
class SpacesController extends ChangeNotifier {
  SpacesController({SyncController? sync, SpacesBackend? backend})
    : _sync = sync ?? SyncController.instance,
      _injected = backend {
    if (backend == null) {
      _wasAvailable = _sync.isConfigured && _sync.isSignedIn;
      _sync.addListener(_onSyncChanged);
    } else {
      _wasAvailable = true;
    }
  }

  static final SpacesController instance = SpacesController();

  final SyncController _sync;

  /// 测试注入的后端；为 null 时使用 Supabase 实现。
  final SpacesBackend? _injected;
  SupabaseSpacesBackend? _supabase;

  List<SharedSpace> _spaces = const [];
  bool _loading = false;
  String? _error;
  bool _wasAvailable = false;

  /// 当前账号可见的空间（自己创建的 + 被邀请加入的）。
  List<SharedSpace> get spaces => _spaces;
  bool get loading => _loading;
  String? get error => _error;

  /// 是否已配置同步服务（未配置时共享空间整体不可用）。
  bool get configured => _injected != null || _sync.isConfigured;

  /// 是否已登录同步账号（测试注入后端时视为可用）。
  bool get signedIn => _injected != null || _sync.isSignedIn;

  /// 后端是否可调用。
  bool get available => signedIn && configured;

  /// 当前登录用户 ID，用于区分创建者与本账号分享的文章。
  String? get currentUserId => _sync.account?.userId;

  @override
  void dispose() {
    if (_injected == null) _sync.removeListener(_onSyncChanged);
    super.dispose();
  }

  SpacesBackend? _resolve() {
    final injected = _injected;
    if (injected != null) return injected;
    if (!_sync.isConfigured || !_sync.isSignedIn) return null;
    final client = _sync.client;
    if (client == null) return null;
    return _supabase ??= SupabaseSpacesBackend(client);
  }

  SpacesBackend _require() {
    final backend = _resolve();
    if (backend == null) {
      throw SpaceException(
        _sync.isConfigured ? '请先在设置中登录同步账号' : '未配置同步服务，无法使用共享空间',
      );
    }
    return backend;
  }

  void _onSyncChanged() {
    final available = this.available;
    if (available == _wasAvailable) return;
    _wasAvailable = available;
    if (available) {
      unawaited(loadSpaces());
    } else {
      _supabase = null;
      _spaces = const [];
      _error = null;
      _loading = false;
      notifyListeners();
    }
  }

  /// 刷新可见的空间列表。不可用时直接清空。
  Future<void> loadSpaces() async {
    final backend = _resolve();
    if (backend == null) {
      if (_spaces.isNotEmpty || _error != null || _loading) {
        _spaces = const [];
        _error = null;
        _loading = false;
        notifyListeners();
      }
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final list = await backend.fetchSpaces();
      if (_resolve() == backend) _spaces = list;
    } catch (error) {
      if (_resolve() == backend) _error = describeSpaceError(error);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 新建空间，成功后插入列表顶部。
  Future<SharedSpace> createSpace({
    required String name,
    String description = '',
  }) async {
    final backend = _require();
    final trimmedName = name.trim();
    final trimmedDesc = description.trim();
    if (trimmedName.isEmpty) throw const SpaceException('请输入空间名称');
    if (trimmedName.length > 30) {
      throw const SpaceException('空间名称不能超过 30 个字');
    }
    if (trimmedDesc.length > 120) {
      throw const SpaceException('空间简介不能超过 120 个字');
    }
    try {
      final space = await backend.createSpace(
        name: trimmedName,
        description: trimmedDesc,
      );
      if (_resolve() == backend) {
        _spaces = [space, ..._spaces.where((item) => item.id != space.id)];
        _error = null;
        notifyListeners();
      }
      return space;
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
  }

  /// 删除空间（仅创建者可操作）。
  Future<void> deleteSpace(SharedSpace space) async {
    final backend = _require();
    try {
      await backend.deleteSpace(space.id);
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
    _spaces = _spaces.where((item) => item.id != space.id).toList();
    notifyListeners();
  }

  /// 空间成员列表。
  Future<List<SpaceMember>> fetchMembers(String spaceId) async {
    final backend = _require();
    try {
      return await backend.fetchMembers(spaceId);
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
  }

  /// 允许指定邮箱的同步账号进入空间（仅创建者可操作）。
  Future<void> inviteMember(String spaceId, String email) async {
    final backend = _require();
    final normalized = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(normalized)) {
      throw const SpaceException('请输入有效的邮箱地址');
    }
    try {
      await backend.inviteMember(spaceId, normalized);
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
  }

  /// 移除成员（创建者移除他人）或退出空间（成员移除自己）。
  Future<void> removeMember(String spaceId, String userId) async {
    final backend = _require();
    try {
      await backend.removeMember(spaceId, userId);
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
  }

  /// 空间里分享的文章，按分享时间倒序。
  Future<List<SharedArticle>> fetchArticles(String spaceId) async {
    final backend = _require();
    try {
      return await backend.fetchArticles(spaceId);
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
  }

  /// 把一篇文章分享到空间。微信链接会被规范化，避免同一篇重复出现。
  Future<void> shareArticle(String spaceId, ReaderDoc doc) async {
    final backend = _require();
    final url = normalizeArticleUrl(doc.url.trim());
    if (url.isEmpty || !url.contains('://')) {
      throw const SpaceException('这篇文章没有可分享的链接');
    }
    final title = doc.title.trim().isEmpty ? hostLabel(url) : doc.title.trim();
    final normalized = ReaderDoc(
      id: doc.id,
      title: title,
      url: url,
      author: doc.author,
      sourceName: doc.sourceName,
      summary: doc.summary,
      imageUrl: doc.imageUrl,
    );
    try {
      await backend.shareArticle(spaceId, normalized);
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
  }

  /// 移除空间里的分享（分享者本人或创建者可操作）。
  Future<void> removeArticle(SharedArticle article) async {
    final backend = _require();
    try {
      await backend.removeArticle(article.id);
    } catch (error) {
      throw SpaceException(describeSpaceError(error));
    }
  }
}
