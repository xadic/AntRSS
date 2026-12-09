import 'package:antrss/models/models.dart';
import 'package:antrss/services/intent_links.dart';
import 'package:antrss/services/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('外部打开的微信链接默认收藏到未分类', () async {
    final store = AppStore.forTesting();
    await store.load();

    final result = await store.importExternalLink(
      'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc'
      '&chksm=deadbeef&scene=21#wechat_redirect',
    );

    expect(result.saved, isTrue);
    expect(
      result.doc.url,
      'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc',
    );
    final bookmark = store.bookmarkOf(result.doc.url);
    expect(bookmark, isNotNull);
    expect(bookmark!.categoryId, BookmarkCategory.defaultCategoryId);
    expect(
      store.bookmarksIn(BookmarkCategory.defaultCategoryId),
      hasLength(1),
    );
  });

  test('重复打开同一链接不会重复收藏，也不改动已有分类', () async {
    final store = AppStore.forTesting();
    await store.load();
    const link = 'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc';

    final first = await store.importExternalLink(link);
    expect(first.saved, isTrue);

    store.setBookmarkCategory(first.doc.url, 'cat_tech');
    final second = await store.importExternalLink('$link&scene=4&chksm=xyz');

    expect(second.saved, isFalse);
    expect(store.bookmarks, hasLength(1));
    expect(store.bookmarkOf(link)?.categoryId, 'cat_tech');
    expect(store.bookmarkOf(link)?.isDeleted, isFalse);
  });

  test('原生端转交的链接会进入链接流', () async {
    final received = <String>[];
    final sub = IntentLinks.instance.links.listen(received.add);
    await IntentLinks.instance.attach();

    const link = 'https://mp.weixin.qq.com/s?__biz=MzA5&mid=265&idx=1&sn=abc';
    final data = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('onLink', link),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(IntentLinks.channel.name, data, (_) {});
    await Future<void>.delayed(Duration.zero);

    expect(received, [link]);
    await sub.cancel();
  });
}
