import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/spaces/space_models.dart';
import '../services/spaces/spaces_backend.dart';
import '../services/spaces/spaces_controller.dart';
import '../services/sync/sync_controller.dart';
import 'dialogs.dart';
import 'widgets/common.dart';

/// 阅读页「分享到共享空间」流程：校验登录 → 选择空间 → 分享 → 提示。
Future<void> shareDocToSpace(BuildContext context, ReaderDoc doc) async {
  final sync = SyncController.instance;
  if (!sync.isConfigured) {
    showToast(context, '共享空间需要先配置同步服务');
    return;
  }
  if (!sync.isSignedIn) {
    showToast(context, '请先在设置中登录同步账号');
    return;
  }
  final space = await pickShareSpace(context);
  if (space == null || !context.mounted) return;
  try {
    await SpacesController.instance.shareArticle(space.id, doc);
    if (!context.mounted) return;
    showToast(context, '已分享到「${space.name}」');
  } catch (error) {
    if (!context.mounted) return;
    showToast(context, describeSpaceError(error));
  }
}

/// 选择要分享到的空间；没有空间时可当场新建。返回 null 表示取消。
Future<SharedSpace?> pickShareSpace(
  BuildContext context, {
  SpacesController? controller,
}) async {
  final ctrl = controller ?? SpacesController.instance;
  if (ctrl.spaces.isEmpty) {
    await ctrl.loadSpaces();
  }
  if (!context.mounted) return null;
  return showDialog<SharedSpace>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('分享到共享空间'),
      content: SizedBox(
        width: 340,
        child: ctrl.spaces.isEmpty
            ? Text(
                ctrl.error ?? '还没有共享空间，可以先新建一个，再分享给被邀请的成员。',
                style: const TextStyle(height: 1.6),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final space in ctrl.spaces)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.groups_2_outlined),
                      title: Text(
                        space.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle:
                          space.description.trim().isEmpty
                              ? null
                              : Text(
                                space.description.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                      onTap: () => Navigator.of(dialogContext).pop(space),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('取消'),
        ),
        if (ctrl.spaces.isEmpty)
          FilledButton(
            onPressed: () async {
              final name = await showTextPrompt(
                dialogContext,
                title: '新建共享空间',
                hint: '空间名称（例如：家人分享）',
              );
              if (name == null || name.trim().isEmpty) return;
              try {
                final space = await ctrl.createSpace(name: name.trim());
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(space);
                }
              } catch (error) {
                if (dialogContext.mounted) {
                  showToast(dialogContext, describeSpaceError(error));
                }
              }
            },
            child: const Text('新建空间'),
          ),
      ],
    ),
  );
}
