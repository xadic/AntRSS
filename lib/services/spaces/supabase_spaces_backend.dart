import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/models.dart';
import 'space_models.dart';
import 'spaces_backend.dart';

/// 基于 Supabase / PostgREST 的共享空间后端。
///
/// 表结构与行级权限见仓库根目录 `supabase/spaces.sql`：
/// 所有权限都由数据库 RLS 与 `space_invite` RPC 裁决，客户端只做读写。
class SupabaseSpacesBackend implements SpacesBackend {
  SupabaseSpacesBackend(this._client);

  final SupabaseClient _client;

  @override
  Future<List<SharedSpace>> fetchSpaces() async {
    try {
      final data = await _client
          .from('shared_spaces')
          .select()
          .order('created_at', ascending: false);
      return _list(data).map(SharedSpace.fromMap).toList();
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<SharedSpace> createSpace({
    required String name,
    required String description,
  }) async {
    try {
      final data = await _client
          .from('shared_spaces')
          .insert({'name': name, 'description': description})
          .select()
          .single();
      final map = _map(data);
      if (map['id'] == null) {
        throw const SpaceException('创建空间失败，请稍后重试');
      }
      return SharedSpace.fromMap(map);
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<void> deleteSpace(String spaceId) async {
    try {
      await _client.from('shared_spaces').delete().eq('id', spaceId);
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<List<SpaceMember>> fetchMembers(String spaceId) async {
    try {
      final data = await _client
          .from('shared_space_members')
          .select()
          .eq('space_id', spaceId)
          .order('joined_at', ascending: true);
      return _list(data).map(SpaceMember.fromMap).toList();
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<void> inviteMember(String spaceId, String email) async {
    try {
      await _client.rpc(
        'space_invite',
        params: {'p_space': spaceId, 'p_email': email},
      );
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<void> removeMember(String spaceId, String userId) async {
    try {
      await _client
          .from('shared_space_members')
          .delete()
          .eq('space_id', spaceId)
          .eq('user_id', userId);
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<List<SharedArticle>> fetchArticles(String spaceId) async {
    try {
      final data = await _client
          .from('shared_articles')
          .select()
          .eq('space_id', spaceId)
          .order('shared_at', ascending: false);
      return _list(data).map(SharedArticle.fromMap).toList();
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<void> shareArticle(String spaceId, ReaderDoc doc) async {
    try {
      final imageUrl = doc.imageUrl?.trim() ?? '';
      await _client.from('shared_articles').insert({
        'space_id': spaceId,
        'url': doc.url,
        'title': doc.title,
        'summary': doc.summary,
        'author': doc.author,
        'source_name': doc.sourceName,
        if (imageUrl.isNotEmpty) 'image_url': imageUrl,
      });
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  @override
  Future<void> removeArticle(String articleId) async {
    try {
      await _client.from('shared_articles').delete().eq('id', articleId);
    } on PostgrestException catch (error) {
      throw SpaceException(_postgrestMessage(error));
    } on AuthException catch (error) {
      throw SpaceException(_authMessage(error.message));
    }
  }

  static List<Map<String, dynamic>> _list(Object? data) {
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => row.map((key, value) => MapEntry('$key', value)))
        .toList();
  }

  static Map<String, dynamic> _map(Object? data) {
    if (data is Map) {
      return data.map((key, value) => MapEntry('$key', value));
    }
    return const {};
  }

  static String _postgrestMessage(PostgrestException error) {
    final code = error.code ?? '';
    final text = error.message;
    final lower = text.toLowerCase();
    if (code == 'PGRST205' ||
        code == '42P01' ||
        lower.contains('could not find the table') ||
        lower.contains('schema cache')) {
      return '共享空间后端尚未安装，请先在 Supabase 执行 supabase/spaces.sql';
    }
    if (code == 'PGRST202' || lower.contains('could not find the function')) {
      return '共享空间后端尚未安装，请先在 Supabase 执行 supabase/spaces.sql';
    }
    if (code == '23505') {
      return '这篇文章已经在该空间里了';
    }
    if (lower.contains('permission denied')) {
      return '共享空间数据库授权不完整，请在 Supabase 重新执行 supabase/spaces.sql';
    }
    if (code == '42501' || lower.contains('row-level security')) {
      return '没有权限执行该操作（只有空间创建者可以管理成员）';
    }
    if (lower.contains('jwt') || lower.contains('not authenticated')) {
      return '登录状态已失效，请重新登录';
    }
    // space_invite 里主动 raise exception 的中文提示
    if (code == 'P0001') return text;
    return '共享空间服务出错：$text';
  }

  static String _authMessage(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('jwt') || lower.contains('not authenticated')) {
      return '登录状态已失效，请重新登录';
    }
    return message;
  }
}
