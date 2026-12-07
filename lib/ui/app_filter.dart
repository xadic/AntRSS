/// 文章列表筛选条件。
class AppFilter {
  const AppFilter({
    this.feedId,
    this.unreadOnly = false,
    this.starredOnly = false,
  });

  const AppFilter.all()
    : feedId = null,
      unreadOnly = false,
      starredOnly = false;

  const AppFilter.unread()
    : feedId = null,
      unreadOnly = true,
      starredOnly = false;

  const AppFilter.starred()
    : feedId = null,
      unreadOnly = false,
      starredOnly = true;

  final String? feedId;
  final bool unreadOnly;
  final bool starredOnly;

  bool get isAll => feedId == null && !unreadOnly && !starredOnly;
  bool get isUnread => feedId == null && unreadOnly;
  bool get isStarred => feedId == null && starredOnly;

  AppFilter copyWithFeed(String? id) =>
      AppFilter(feedId: id, unreadOnly: unreadOnly, starredOnly: starredOnly);

  @override
  bool operator ==(Object other) =>
      other is AppFilter &&
      other.feedId == feedId &&
      other.unreadOnly == unreadOnly &&
      other.starredOnly == starredOnly;

  @override
  int get hashCode => Object.hash(feedId, unreadOnly, starredOnly);
}
