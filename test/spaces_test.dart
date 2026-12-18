import 'dart:async';

import 'package:antrss/models/models.dart';
import 'package:antrss/services/spaces/space_models.dart';
import 'package:antrss/services/spaces/spaces_backend.dart';
import 'package:antrss/services/spaces/spaces_controller.dart';
import 'package:antrss/ui/spaces_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 内存后端：模拟空间、成员与文章的存储与权限校验。
class _FakeSpacesBackend implements SpacesBackend {
  final List<SharedSpace> spaces = [];
  final Map<String, List<SpaceMember>> members = {};
  final Map<String, List<SharedArticle>> articles = {};
  int _seq = 0;
  Completer<void>? fetchGate;

  @override
  Future<List<SharedSpace>> fetchSpaces() async => List.of(spaces);

  @override
  Future<SharedSpace> createSpace({
    required String name,
    required String description,
  }) async {
    final space = SharedSpace(
      id: 'space-${++_seq}',
      name: name,
      description: description,
      ownerId: 'me',
      ownerEmail: 'me@example.com',
      createdAt: DateTime.now(),
    );
    spaces.insert(0, space);
    members[space.id] = [
      SpaceMember(
        spaceId: space.id,
        userId: 'me',
        email: 'me@example.com',
        role: 'owner',
      ),
    ];
    return space;
  }

  @override
  Future<void> deleteSpace(String spaceId) async {
    spaces.removeWhere((space) => space.id == spaceId);
  }

  @override
  Future<List<SpaceMember>> fetchMembers(String spaceId) async {
    final gate = fetchGate;
    if (gate != null) await gate.future;
    return List.of(members[spaceId] ?? const []);
  }

  @override
  Future<void> inviteMember(String spaceId, String email) async {
    final list = members.putIfAbsent(spaceId, () => []);
    list.add(
      SpaceMember(
        spaceId: spaceId,
        userId: 'user-$email',
        email: email,
      ),
    );
  }

  @override
  Future<void> removeMember(String spaceId, String userId) async {
    members[spaceId]?.removeWhere((member) => member.userId == userId);
  }

  @override
  Future<List<SharedArticle>> fetchArticles(String spaceId) async {
    final gate = fetchGate;
    if (gate != null) await gate.future;
    return List.of(articles[spaceId] ?? const []);
  }

  @override
  Future<void> shareArticle(String spaceId, ReaderDoc doc) async {
    final list = articles.putIfAbsent(spaceId, () => []);
    if (list.any((article) => article.url == doc.url)) {
      throw const SpaceException('这篇文章已经在该空间里了');
    }
    list.insert(
      0,
      SharedArticle(
        id: 'article-${++_seq}',
        spaceId: spaceId,
        url: doc.url,
        title: doc.title,
        summary: doc.summary,
        author: doc.author,
        sourceName: doc.sourceName,
        sharedBy: 'me',
        sharedByEmail: 'me@example.com',
        sharedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> removeArticle(String articleId) async {
    for (final list in articles.values) {
      list.removeWhere((article) => article.id == articleId);
    }
  }
}

void main() {
  test('创建空间：校验名称、更新列表、可删除', () async {
    final backend = _FakeSpacesBackend();
    final controller = SpacesController(backend: backend);
    addTearDown(controller.dispose);

    expect(controller.available, isTrue);
    await controller.loadSpaces();
    expect(controller.spaces, isEmpty);

    final space = await controller.createSpace(name: '  家人分享  ');
    expect(space.name, '家人分享');
    expect(controller.spaces.single.id, space.id);

    await expectLater(
      controller.createSpace(name: '   '),
      throwsA(isA<SpaceException>()),
    );
    await expectLater(
      controller.createSpace(name: 'a' * 31),
      throwsA(isA<SpaceException>()),
    );

    await controller.deleteSpace(space);
    expect(controller.spaces, isEmpty);
    expect(backend.spaces, isEmpty);
  });

  test('邀请成员：邮箱规范化并校验格式', () async {
    final backend = _FakeSpacesBackend();
    final controller = SpacesController(backend: backend);
    addTearDown(controller.dispose);
    final space = await controller.createSpace(name: '技术交流');

    await controller.inviteMember(space.id, '  Friend@Example.com ');
    final members = await controller.fetchMembers(space.id);
    expect(members.map((m) => m.email), contains('friend@example.com'));
    expect(members.first.isOwner, isTrue);

    await expectLater(
      controller.inviteMember(space.id, 'not-an-email'),
      throwsA(isA<SpaceException>()),
    );

    final invited = members.firstWhere((m) => !m.isOwner);
    await controller.removeMember(space.id, invited.userId);
    final after = await controller.fetchMembers(space.id);
    expect(after.any((m) => m.userId == invited.userId), isFalse);
  });

  test('分享文章：微信链接规范化、重复提示、空标题兜底', () async {
    final backend = _FakeSpacesBackend();
    final controller = SpacesController(backend: backend);
    addTearDown(controller.dispose);
    final space = await controller.createSpace(name: '读书会');

    const noisy =
        'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc'
        '&chksm=zz&scene=21#wechat_redirect';
    await controller.shareArticle(
      space.id,
      ReaderDoc(
        id: noisy,
        title: '测试文章',
        url: noisy,
        author: '作者',
        sourceName: '公众号',
        summary: '摘要',
      ),
    );

    final shared = await controller.fetchArticles(space.id);
    expect(shared, hasLength(1));
    expect(
      shared.single.url,
      'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc',
    );
    expect(shared.single.title, '测试文章');
    expect(shared.single.toDoc().title, '测试文章');

    await expectLater(
      controller.shareArticle(
        space.id,
        ReaderDoc(id: noisy, title: '另一标题', url: noisy),
      ),
      throwsA(
        isA<SpaceException>().having(
          (error) => error.message,
          'message',
          contains('已经在'),
        ),
      ),
    );

    await controller.removeArticle(shared.single);
    expect(await controller.fetchArticles(space.id), isEmpty);

    await controller.shareArticle(
      space.id,
      ReaderDoc(id: noisy, title: '   ', url: noisy),
    );
    final fallback = await controller.fetchArticles(space.id);
    expect(fallback.single.title, 'mp.weixin.qq.com');
  });

  test('解析空间、成员与分享文章数据', () {
    final space = SharedSpace.fromMap({
      'id': 's1',
      'name': '空间',
      'description': '说明',
      'owner_id': 'u1',
      'owner_email': 'owner@example.com',
      'created_at': '2026-12-10T02:56:14Z',
    });
    expect(space.ownerEmail, 'owner@example.com');
    expect(space.isOwner('u1'), isTrue);
    expect(space.isOwner('u2'), isFalse);
    expect(space.createdAt, isNotNull);

    final member = SpaceMember.fromMap({
      'space_id': 's1',
      'user_id': 'u1',
      'email': 'owner@example.com',
      'role': 'owner',
    });
    expect(member.isOwner, isTrue);

    final article = SharedArticle.fromMap({
      'id': 'a1',
      'space_id': 's1',
      'url': 'https://example.com/post',
      'title': '',
      'image_url': '  ',
      'shared_by': null,
      'shared_at': '2026-12-10T02:56:14Z',
    });
    expect(article.imageUrl, isNull);
    expect(article.sharedBy, isNull);
    expect(article.toDoc().title, 'example.com');
    expect(article.toDoc().url, 'https://example.com/post');
  });

  testWidgets('未配置同步服务时共享空间显示说明', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: SpacesView(onOpenSettings: () {})),
    );
    await tester.pump();

    expect(find.text('共享空间'), findsOneWidget);
    expect(find.text('共享空间需要同步服务'), findsOneWidget);
  });

  testWidgets('空间详情展示成员与分享的文章', (tester) async {
    final backend = _FakeSpacesBackend();
    final controller = SpacesController(backend: backend);
    addTearDown(controller.dispose);
    final space = await controller.createSpace(name: '技术交流');
    await controller.inviteMember(space.id, 'friend@example.com');
    await controller.shareArticle(
      space.id,
      ReaderDoc(
        id: 'https://example.com/a',
        title: '共享文章标题',
        url: 'https://example.com/a',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SpaceDetailPage(space: space, controller: controller),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('技术交流'), findsOneWidget);
    expect(find.text('friend@example.com'), findsOneWidget);
    expect(find.text('共享文章标题'), findsOneWidget);
    expect(find.text('成员'), findsOneWidget);
    expect(find.text('分享的文章'), findsOneWidget);
  });

  test('空间详情缓存：创建后立即可用，变更后正确更新', () async {
    final backend = _FakeSpacesBackend();
    final controller = SpacesController(backend: backend);
    addTearDown(controller.dispose);

    final space = await controller.createSpace(name: '家庭空间');
    final seeded = controller.cachedMembers(space.id);
    expect(seeded, isNotNull);
    expect(seeded!.single.userId, 'me');
    expect(seeded.single.isOwner, isTrue);
    expect(controller.cachedArticles(space.id), isEmpty);

    await controller.inviteMember(space.id, 'friend@example.com');
    expect(controller.cachedMembers(space.id), isNull);
    final members = await controller.fetchMembers(space.id);
    expect(controller.cachedMembers(space.id), hasLength(members.length));

    await controller.shareArticle(
      space.id,
      ReaderDoc(
        id: 'https://example.com/post',
        title: '文章',
        url: 'https://example.com/post',
      ),
    );
    expect(controller.cachedArticles(space.id), isNull);
    final shared = await controller.fetchArticles(space.id);
    expect(controller.cachedArticles(space.id), hasLength(1));

    await controller.removeArticle(shared.single);
    expect(controller.cachedArticles(space.id), isEmpty);
  });

  testWidgets('进入刚创建的空间时先用缓存立即展示，网络刷新在后台进行', (tester) async {
    final backend = _FakeSpacesBackend();
    final controller = SpacesController(backend: backend);
    addTearDown(controller.dispose);
    final space = await controller.createSpace(name: '新空间');
    backend.fetchGate = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        home: SpaceDetailPage(space: space, controller: controller),
      ),
    );
    await tester.pump();

    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.textContaining('空间里还没有文章'), findsOneWidget);
    expect(find.textContaining('正在加载'), findsNothing);

    backend.fetchGate!.complete();
    await tester.pump();
    expect(find.text('me@example.com'), findsOneWidget);
  });
}
