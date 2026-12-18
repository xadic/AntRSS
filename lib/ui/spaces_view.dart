import 'package:flutter/material.dart';

import '../services/spaces/space_models.dart';
import '../services/spaces/spaces_backend.dart';
import '../services/spaces/spaces_controller.dart';
import '../services/sync/sync_controller.dart';
import '../utils/utils.dart';
import 'dialogs.dart';
import 'reader_view.dart';
import 'widgets/common.dart';

/// 共享空间分区：空间列表、新建，以及进入空间详情。
class SpacesView extends StatefulWidget {
  const SpacesView({super.key, required this.onOpenSettings});

  /// 未登录时引导用户去设置页登录同步账号。
  final VoidCallback onOpenSettings;

  @override
  State<SpacesView> createState() => _SpacesViewState();
}

class _SpacesViewState extends State<SpacesView> {
  final controller = SpacesController.instance;
  final sync = SyncController.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.loadSpaces();
    });
  }

  Future<void> _refresh() async {
    await controller.loadSpaces();
    if (!mounted) return;
    final error = controller.error;
    if (error != null) showToast(context, error);
  }

  Future<void> _create() async {
    final name = await showTextPrompt(
      context,
      title: '新建共享空间',
      hint: '空间名称（例如：家人分享）',
    );
    if (name == null || !mounted) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      showToast(context, '请输入空间名称');
      return;
    }
    try {
      final space = await controller.createSpace(name: trimmed);
      if (!mounted) return;
      showToast(context, '已创建「${space.name}」');
      await _openDetail(space);
    } catch (error) {
      if (!mounted) return;
      showToast(context, describeSpaceError(error));
    }
  }

  Future<void> _openDetail(SharedSpace space) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SpaceDetailPage(space: space)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([controller, sync]),
      builder: (context, _) {
        final available = controller.available;
        return Scaffold(
          backgroundColor: scheme.surface,
          appBar: AppBar(
            title: const Text('共享空间'),
            actions: [
              if (available)
                TipIconButton(
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新',
                  onPressed: controller.loading ? null : _refresh,
                ),
              const SizedBox(width: 6),
            ],
          ),
          floatingActionButton: available
              ? FloatingActionButton.extended(
                  onPressed: _create,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('新建空间'),
                )
              : null,
          body: _buildBody(context),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    if (!controller.configured) {
      return const EmptyState(
        icon: Icons.groups_2_outlined,
        title: '共享空间需要同步服务',
        description:
            '共享空间保存在 Supabase 云端，需要先配置同步服务（SUPABASE_URL / '
            'SUPABASE_ANON_KEY）并登录同步账号。未配置时其他离线功能不受影响。',
      );
    }
    if (!controller.signedIn) {
      return EmptyState(
        icon: Icons.lock_outline_rounded,
        title: '登录后使用共享空间',
        description: '共享空间与你的同步账号绑定：登录后可以创建空间、允许指定账号进入，并在空间里分享文章。',
        action: FilledButton.icon(
          onPressed: widget.onOpenSettings,
          icon: const Icon(Icons.login_rounded, size: 18),
          label: const Text('去登录'),
        ),
      );
    }
    final spaces = controller.spaces;
    if (controller.loading && spaces.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (spaces.isEmpty) {
      final error = controller.error;
      if (error != null) {
        return EmptyState(
          icon: Icons.cloud_off_rounded,
          title: '加载共享空间失败',
          description: error,
          action: OutlinedButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('重试'),
          ),
        );
      }
      return EmptyState(
        icon: Icons.groups_2_outlined,
        title: '还没有共享空间',
        description: '创建一个共享空间，邀请指定的同步账号进入；空间里的每位成员都可以分享文章。',
        action: FilledButton.icon(
          onPressed: _create,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('新建空间'),
        ),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final myId = controller.currentUserId;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          if (controller.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 15,
                    color: scheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '刷新失败：${controller.error}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          for (final space in spaces)
            Card(
              elevation: 0,
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                leading: CircleAvatar(
                  backgroundColor: scheme.primary.withValues(alpha: 0.14),
                  foregroundColor: scheme.primary,
                  child: const Icon(Icons.groups_2_rounded, size: 20),
                ),
                title: Text(
                  space.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  [
                    if (space.description.trim().isNotEmpty)
                      space.description.trim(),
                    space.isOwner(myId)
                        ? '我创建的'
                        : '由 ${space.ownerEmail.isEmpty ? '其他成员' : space.ownerEmail} 创建',
                  ].join('\n'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                isThreeLine: space.description.trim().isNotEmpty,
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openDetail(space),
              ),
            ),
        ],
      ),
    );
  }
}

/// 空间详情：成员管理（邀请 / 移除 / 退出）、共享文章列表与移除。
class SpaceDetailPage extends StatefulWidget {
  const SpaceDetailPage({super.key, required this.space, this.controller});

  final SharedSpace space;

  /// 仅测试注入；默认使用全局 [SpacesController.instance]。
  final SpacesController? controller;

  @override
  State<SpaceDetailPage> createState() => _SpaceDetailPageState();
}

class _SpaceDetailPageState extends State<SpaceDetailPage> {
  late final SpacesController _controller =
      widget.controller ?? SpacesController.instance;

  List<SpaceMember> _members = const [];
  List<SharedArticle> _articles = const [];
  bool _loadingMembers = true;
  bool _loadingArticles = true;
  bool _busy = false;
  String? _membersError;
  String? _articlesError;

  bool get _loading => _loadingMembers || _loadingArticles;
  String? get _error => _membersError ?? _articlesError;
  String? get _myId => _controller.currentUserId;
  bool get _isOwner => widget.space.isOwner(_myId);

  @override
  void initState() {
    super.initState();
    final cachedMembers = _controller.cachedMembers(widget.space.id);
    final cachedArticles = _controller.cachedArticles(widget.space.id);
    _members = cachedMembers ?? const [];
    _articles = cachedArticles ?? const [];
    _loadingMembers = cachedMembers == null;
    _loadingArticles = cachedArticles == null;
    // 有缓存时先展示，再后台静默刷新；没有缓存则并行加载并分别更新
    _loadMembers(silent: cachedMembers != null);
    _loadArticles(silent: cachedArticles != null);
  }

  Future<void> _loadMembers({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loadingMembers = true;
        _membersError = null;
      });
    }
    try {
      final members = await _controller.fetchMembers(widget.space.id);
      if (!mounted) return;
      setState(() {
        _members = members;
        _loadingMembers = false;
        _membersError = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = describeSpaceError(error);
      setState(() {
        _loadingMembers = false;
        _membersError = message;
      });
      if (silent) showToast(context, message);
    }
  }

  Future<void> _loadArticles({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loadingArticles = true;
        _articlesError = null;
      });
    }
    try {
      final articles = await _controller.fetchArticles(widget.space.id);
      if (!mounted) return;
      setState(() {
        _articles = articles;
        _loadingArticles = false;
        _articlesError = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = describeSpaceError(error);
      setState(() {
        _loadingArticles = false;
        _articlesError = message;
      });
      if (silent) showToast(context, message);
    }
  }

  Future<void> _reload() async {
    await Future.wait([
      _loadMembers(silent: true),
      _loadArticles(silent: true),
    ]);
  }

  Future<bool> _runAction(
    Future<void> Function() action,
    String success,
  ) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return true;
      showToast(context, success);
      return true;
    } catch (error) {
      if (!mounted) return false;
      showToast(context, describeSpaceError(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _invite() async {
    final email = await showTextPrompt(
      context,
      title: '邀请成员',
      hint: '对方的同步账号邮箱',
    );
    if (email == null || !mounted) return;
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      showToast(context, '请输入邮箱');
      return;
    }
    final done = await _runAction(
      () => _controller.inviteMember(widget.space.id, trimmed),
      '已允许 $trimmed 进入空间',
    );
    if (done && mounted) await _loadMembers(silent: true);
  }

  Future<void> _removeMember(SpaceMember member) async {
    final ok = await showConfirmDialog(
      context,
      title: '移除成员',
      message:
          '移除后 ${member.email.isEmpty ? '该成员' : member.email} 将无法再进入这个空间，其已分享的文章会保留。',
      confirmText: '移除',
    );
    if (!ok || !mounted) return;
    final done = await _runAction(
      () => _controller.removeMember(widget.space.id, member.userId),
      '已移除成员',
    );
    if (done && mounted) {
      setState(() {
        _members = _members
            .where((item) => item.userId != member.userId)
            .toList();
      });
    }
  }

  Future<void> _leave() async {
    final myId = _myId;
    if (myId == null) return;
    final ok = await showConfirmDialog(
      context,
      title: '退出空间',
      message: '退出后将看不到这个空间里的文章，需要创建者重新邀请才能进入。',
      confirmText: '退出',
    );
    if (!ok || !mounted) return;
    final done = await _runAction(
      () => _controller.removeMember(widget.space.id, myId),
      '已退出空间',
    );
    if (done && mounted) Navigator.of(context).pop();
  }

  Future<void> _deleteSpace() async {
    final ok = await showConfirmDialog(
      context,
      title: '删除空间',
      message: '删除「${widget.space.name}」后，空间里的成员与分享的文章都会一并删除，且无法恢复。',
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    final done = await _runAction(
      () => _controller.deleteSpace(widget.space),
      '空间已删除',
    );
    if (done && mounted) Navigator.of(context).pop();
  }

  Future<void> _removeArticle(SharedArticle article) async {
    final label = article.title.trim().isEmpty
        ? hostLabel(article.url)
        : article.title.trim();
    final ok = await showConfirmDialog(
      context,
      title: '移除分享',
      message: '把「$label」从空间中移除？',
      confirmText: '移除',
    );
    if (!ok || !mounted) return;
    final done = await _runAction(
      () => _controller.removeArticle(article),
      '已移除分享',
    );
    if (done && mounted) {
      setState(() {
        _articles = _articles.where((item) => item.id != article.id).toList();
      });
    }
  }

  void _openArticle(SharedArticle article) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(doc: article.toDoc()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final myId = _myId;
    final isOwner = _isOwner;
    final description = widget.space.description.trim();

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: Text(
          widget.space.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TipIconButton(
            icon: Icons.refresh_rounded,
            tooltip: '刷新',
            onPressed: _loading ? null : _reload,
          ),
          if (isOwner)
            PopupMenuButton<String>(
              tooltip: '空间设置',
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              onSelected: (value) {
                if (value == 'delete') _deleteSpace();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('删除空间'),
                    ],
                  ),
                ),
              ],
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            if (description.isNotEmpty) ...[
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 16,
                      color: scheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            _sectionHeader(
              context,
              '成员',
              trailing: isOwner
                  ? TextButton.icon(
                      onPressed: _busy ? null : _invite,
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 16,
                      ),
                      label: const Text('邀请成员'),
                    )
                  : (myId == null
                        ? null
                        : TextButton(
                            onPressed: _busy ? null : _leave,
                            child: const Text('退出空间'),
                          )),
            ),
            if (_members.isEmpty)
              _loadingMembers
                  ? _loadingPlaceholder(context, '正在加载成员…')
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '暂无成员信息',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
            else
              ..._buildMembers(context, myId, isOwner),
            const SizedBox(height: 18),
            _sectionHeader(context, '分享的文章'),
            if (_articles.isEmpty)
              _loadingArticles
                  ? _loadingPlaceholder(context, '正在加载文章…')
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        '空间里还没有文章。\n在阅读页右上角「⋯ → 分享到共享空间」即可分享。',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.6,
                        ),
                      ),
                    )
            else
              for (final article in _articles)
                _buildArticleTile(context, article, myId, isOwner),
          ],
        ),
      ),
    );
  }

  Widget _loadingPlaceholder(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title, {Widget? trailing}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  List<Widget> _buildMembers(BuildContext context, String? myId, bool isOwner) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return [
      for (final member in _members)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: scheme.primary.withValues(alpha: 0.12),
                foregroundColor: scheme.primary,
                child: Icon(
                  member.isOwner ? Icons.star_rounded : Icons.person_rounded,
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.email.isEmpty ? '未知账号' : member.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (member.isOwner || member.userId == myId)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [
                            if (member.isOwner) '创建者',
                            if (member.userId == myId) '我',
                          ].join(' · '),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (isOwner && !member.isOwner && member.userId != myId)
                TipIconButton(
                  icon: Icons.person_remove_outlined,
                  tooltip: '移除成员',
                  onPressed: _busy ? null : () => _removeMember(member),
                ),
            ],
          ),
        ),
    ];
  }

  Widget _buildArticleTile(
    BuildContext context,
    SharedArticle article,
    String? myId,
    bool isOwner,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canRemove = isOwner || (myId != null && article.sharedBy == myId);
    final by = article.sharedByEmail.isEmpty ? '空间成员' : article.sharedByEmail;
    final when = formatRelative(article.sharedAt);
    final title = article.title.trim().isEmpty
        ? hostLabel(article.url)
        : article.title.trim();
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
        title: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.35,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '$by${when.isEmpty ? '' : ' · $when'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        trailing: canRemove
            ? TipIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: '移除分享',
                onPressed: _busy ? null : () => _removeArticle(article),
              )
            : null,
        onTap: () => _openArticle(article),
      ),
    );
  }
}
