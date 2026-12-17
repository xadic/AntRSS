import '../../models/models.dart';
import 'space_models.dart';

/// 共享空间业务错误，[message] 可直接展示给用户。
class SpaceException implements Exception {
  const SpaceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 把任意异常转成可展示的文案。
String describeSpaceError(Object error) =>
    error is SpaceException ? error.message : '$error';

/// 共享空间后端接口（Supabase 实现见 `supabase_spaces_backend.dart`）。
abstract class SpacesBackend {
  Future<List<SharedSpace>> fetchSpaces();
  Future<SharedSpace> createSpace({
    required String name,
    required String description,
  });
  Future<void> deleteSpace(String spaceId);
  Future<List<SpaceMember>> fetchMembers(String spaceId);
  Future<void> inviteMember(String spaceId, String email);
  Future<void> removeMember(String spaceId, String userId);
  Future<List<SharedArticle>> fetchArticles(String spaceId);
  Future<void> shareArticle(String spaceId, ReaderDoc doc);
  Future<void> removeArticle(String articleId);
}
