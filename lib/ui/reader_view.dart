import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/models.dart';
import '../services/store.dart';
import '../utils/utils.dart';
import 'dialogs.dart';
import 'space_share.dart';
import 'widgets/common.dart';

/// 阅读器：展示文章正文，支持微信文章与任意网页。
class ReaderView extends StatefulWidget {
  const ReaderView({
    super.key,
    required this.doc,
    this.onClose,
    this.embedded = false,
  });

  final ReaderDoc doc;
  final VoidCallback? onClose;
  final bool embedded;

  @override
  State<ReaderView> createState() => _ReaderViewState();
}

class _ReaderViewState extends State<ReaderView> {
  final store = AppStore.instance;
  final ScrollController _scrollController = ScrollController();

  late ReaderDoc _doc = widget.doc;
  late double _fontSize = store.settings.readerFontSize;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.doc.id != widget.doc.id ||
        oldWidget.doc.url != widget.doc.url) {
      _doc = widget.doc;
      _load();
    }
  }

  /// 加载正文：所有 setState 都发生在 await 之后，避免在构建期调用。
  void _load({bool force = false}) {
    _error = null;
    _loading = true;
    _fetch(force);
  }

  Future<void> _fetch(bool force) async {
    try {
      final resolved = await store.resolveDocument(_doc, force: force);
      if (!mounted) return;
      setState(() {
        _doc = resolved;
        _loading = false;
      });
      if (store.settings.markReadOnOpen && resolved.sourceId.isNotEmpty) {
        store.setRead(resolved.id, true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  bool get _bookmarked => store.isBookmarked(_doc.url);

  /// 点击正文图片时以可缩放的大图预览。
  Future<void> _openImagePreview(ImageMetadata image) async {
    final sources = image.sources;
    final url = sources.isEmpty ? '' : sources.first.url;
    if (url.isEmpty) return;
    final size = MediaQuery.sizeOf(context);
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(20),
          child: SizedBox(
            width: size.width * 0.92,
            height: size.height * 0.86,
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 5,
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return const Center(
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) => Center(
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.broken_image_outlined,
                                size: 32,
                                color: theme.colorScheme.error,
                              ),
                              const SizedBox(height: 8),
                              Text('图片加载失败', style: theme.textTheme.bodyMedium),
                              if (image.alt != null &&
                                  image.alt!.trim().isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  image.alt!.trim(),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 4),
                              TextButton(
                                onPressed: () => openExternal(url),
                                child: const Text('在浏览器打开'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton.filledTonal(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleBookmark() async {
    if (_bookmarked) {
      store.deleteBookmark(_doc.url);
      setState(() {});
      showToast(context, '已取消收藏');
      return;
    }
    if (store.categories.length <= 1) {
      await store.saveBookmark(_doc);
      if (!mounted) return;
      setState(() {});
      showToast(context, '已收藏');
      return;
    }
    final categoryId = await showCategoryPicker(
      context,
      categories: store.categories,
      currentId: store.defaultCategory.id,
      title: '收藏到分类',
    );
    if (categoryId == null) return;
    await store.saveBookmark(_doc, categoryId: categoryId);
    if (!mounted) return;
    setState(() {});
    showToast(context, '已收藏到「${store.categoryById(categoryId)?.name ?? ''}」');
  }

  void _changeFontSize(double delta) {
    final next = (_fontSize + delta).clamp(13.0, 26.0);
    if (next == _fontSize) return;
    setState(() => _fontSize = next);
    store.updateSettings(store.settings.copyWith(readerFontSize: next));
  }

  String get _hexPrimary {
    final value = Theme.of(context).colorScheme.primary.toARGB32();
    return '#${value.toRadixString(16).padLeft(8, '0').substring(2)}';
  }

  String? _preparedSource;
  String? _preparedHtml;

  String _readerHtml(String raw) {
    if (_preparedSource == raw && _preparedHtml != null) return _preparedHtml!;
    final prepared = _prepareReaderHtml(raw);
    _preparedSource = raw;
    _preparedHtml = prepared;
    return prepared;
  }

  String _hex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final article = store.articleById(_doc.id);
    final canStar = _doc.sourceId.isNotEmpty && article != null;
    final isStarred = article?.isStarred ?? false;

    return Container(
      color: scheme.surface,
      child: Column(
        children: [
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: Row(
              children: [
                if (widget.onClose != null)
                  TipIconButton(
                    icon: widget.embedded
                        ? Icons.close_rounded
                        : Icons.arrow_back_rounded,
                    tooltip: widget.embedded ? '关闭阅读' : '返回',
                    onPressed: widget.onClose,
                  )
                else
                  const SizedBox(width: 8),
                const SizedBox(width: 4),
                Expanded(
                  child: Row(
                    children: [
                      if (_doc.isWechat) ...[
                        const WechatTag(compact: true),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          _doc.sourceName.isEmpty ? '文章' : _doc.sourceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (canStar)
                  TipIconButton(
                    icon: isStarred
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    color: isStarred ? Colors.amber.shade600 : null,
                    tooltip: isStarred ? '取消星标' : '标为星标',
                    onPressed: () {
                      store.toggleStar(_doc.id);
                      setState(() {});
                    },
                  ),
                TipIconButton(
                  icon: _bookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: _bookmarked ? scheme.primary : null,
                  tooltip: _bookmarked ? '取消收藏' : '收藏到分类',
                  onPressed: _handleBookmark,
                ),
                TipIconButton(
                  icon: Icons.open_in_new_rounded,
                  tooltip: '用浏览器打开原文',
                  onPressed: () => openExternal(_doc.url),
                ),
                _buildMenu(context),
              ],
            ),
          ),
          Expanded(child: _buildBody(context)),
        ],
      ),
    );
  }

  Widget _buildMenu(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '更多',
      icon: const Icon(Icons.more_horiz_rounded, size: 20),
      onSelected: (value) {
        switch (value) {
          case 'smaller':
            _changeFontSize(-1);
          case 'bigger':
            _changeFontSize(1);
          case 'reload':
            _load(force: true);
          case 'copy':
            copyText(context, _doc.url, hint: '链接已复制');
          case 'share':
            unawaited(shareDocToSpace(context, _doc));
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'smaller',
          child: Row(
            children: [
              Icon(Icons.text_decrease_rounded, size: 18),
              SizedBox(width: 10),
              Text('缩小字号'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'bigger',
          child: Row(
            children: [
              Icon(Icons.text_increase_rounded, size: 18),
              SizedBox(width: 10),
              Text('放大字号'),
            ],
          ),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          value: 'reload',
          child: Row(
            children: [
              Icon(Icons.refresh_rounded, size: 18),
              SizedBox(width: 10),
              Text('重新抓取正文'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'copy',
          child: Row(
            children: [
              Icon(Icons.link_rounded, size: 18),
              SizedBox(width: 10),
              Text('复制链接'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              Icon(Icons.group_add_outlined, size: 18),
              SizedBox(width: 10),
              Text('分享到共享空间'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final hasContent =
        _doc.contentHtml.trim().isNotEmpty || _doc.summary.trim().isNotEmpty;

    if (!hasContent && _error != null) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: '正文加载失败',
        description: _error,
        action: Wrap(
          spacing: 10,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _load(force: true),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
            ),
            OutlinedButton.icon(
              onPressed: () => openExternal(_doc.url),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('浏览器打开'),
            ),
          ],
        ),
      );
    }

    if (!hasContent && _loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            SizedBox(height: 16),
            Text('正在抓取正文…', style: TextStyle(fontSize: 13)),
          ],
        ),
      );
    }

    final rawHtml = _doc.contentHtml.trim().isNotEmpty
        ? _doc.contentHtml
        : '<p>${_doc.summary.isEmpty ? '暂无正文内容，请点击右上角用浏览器查看原文。' : _doc.summary}</p>';
    final html = _readerHtml(rawHtml);

    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Container(
            width: double.infinity,
            color: scheme.errorContainer.withValues(alpha: 0.45),
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 15, color: scheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '仅显示摘要，完整正文抓取失败：$_error',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _load(force: true),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final side = ((constraints.maxWidth - 760) / 2)
                  .clamp(20.0, double.infinity)
                  .toDouble();
              return Scrollbar(
                controller: _scrollController,
                child: SelectionArea(
                  child: CustomScrollView(
                    controller: _scrollController,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(side, 26, side, 80),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _doc.title,
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          height: 1.4,
                                          letterSpacing: -0.3,
                                        ),
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      SourceAvatar(
                                        name: _doc.sourceName.isEmpty
                                            ? hostLabel(_doc.url)
                                            : _doc.sourceName,
                                        size: 26,
                                        isWechat: _doc.isWechat,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          [
                                            if (_doc.sourceName.isNotEmpty)
                                              _doc.sourceName,
                                            if (_doc.author.isNotEmpty)
                                              _doc.author,
                                            if (_doc.publishedAt != null)
                                              formatDateTime(_doc.publishedAt),
                                          ].join(' · '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  Divider(
                                    color: scheme.outlineVariant.withValues(
                                      alpha: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                              ),
                            ),
                            // 大文章（例如含几百个数学公式）需要按块懒构建，
                            // 否则所有公式会在首帧一次性解析并布局，导致打开与滑动卡顿
                            HtmlWidget(
                              html,
                              renderMode: RenderMode.sliverList,
                              key: ValueKey('${_doc.id}_${_fontSize.round()}'),
                              textStyle: theme.textTheme.bodyLarge?.copyWith(
                                fontSize: _fontSize,
                                height: 1.85,
                                color: scheme.onSurface.withValues(alpha: 0.92),
                              ),
                              onTapUrl: (url) async {
                                await openExternal(url);
                                return true;
                              },
                              onTapImage: _openImagePreview,
                              customStylesBuilder: (element) {
                                switch (element.localName) {
                                  case 'img':
                                    return {
                                      'max-width': '100%',
                                      'height': 'auto',
                                    };
                                  case 'a':
                                    return {
                                      'color': _hexPrimary,
                                      'text-decoration': 'none',
                                    };
                                  case 'h1':
                                  case 'h2':
                                  case 'h3':
                                    return {
                                      'font-weight': '700',
                                      'line-height': '1.5',
                                      'margin': '18px 0 8px',
                                    };
                                  case 'p':
                                    return {'margin': '0 0 14px'};
                                  case 'blockquote':
                                    return {
                                      'margin': '14px 0',
                                      'padding': '10px 14px',
                                      'background-color': _hex(
                                        scheme.surfaceContainerHighest,
                                      ),
                                    };
                                  case 'pre':
                                    return {
                                      'padding': '12px 14px',
                                      'background-color': _hex(
                                        scheme.surfaceContainerHighest,
                                      ),
                                    };
                                  case 'code':
                                    return {
                                      'background-color': _hex(
                                        scheme.surfaceContainerHighest,
                                      ),
                                    };
                                  case 'hr':
                                    return {'margin': '20px 0'};
                                  default:
                                    return null;
                                }
                              },
                              customWidgetBuilder: (element) {
                                final formula = element
                                    .attributes['data-formula']
                                    ?.trim();
                                if (formula == null || formula.isEmpty) {
                                  return null;
                                }
                                return InlineCustomWidget(
                                  alignment: PlaceholderAlignment.middle,
                                  child: _FormulaView(
                                    formula: formula,
                                    fontSize: _fontSize,
                                    color: scheme.onSurface.withValues(
                                      alpha: 0.92,
                                    ),
                                  ),
                                );
                              },
                            ),
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 36),
                                  Divider(
                                    color: scheme.outlineVariant.withValues(
                                      alpha: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '内容来自网络，版权归原作者所有',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: scheme
                                                    .onSurfaceVariant
                                                    .withValues(alpha: 0.8),
                                              ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () =>
                                            openExternal(_doc.url),
                                        icon: const Icon(
                                          Icons.open_in_new_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('查看原文'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 独立页面的阅读器（窄屏 / 移动端使用）。
class ReaderPage extends StatelessWidget {
  const ReaderPage({super.key, required this.doc});

  final ReaderDoc doc;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ReaderView(
          doc: doc,
          onClose: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

/// 行内数学公式：按 LaTeX 渲染，解析失败时回退为源码文本。
class _FormulaView extends StatelessWidget {
  const _FormulaView({
    required this.formula,
    required this.fontSize,
    required this.color,
  });

  final String formula;
  final double fontSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final math = Math.tex(
      formula,
      mathStyle: MathStyle.text,
      textStyle: TextStyle(fontSize: fontSize, color: color),
      onErrorFallback: (error) => Text(
        formula,
        style: TextStyle(
          fontSize: fontSize * 0.95,
          fontStyle: FontStyle.italic,
          color: color,
        ),
      ),
    );
    // 手机窄屏上长公式（矩阵、多行推导）会超出正文宽度被裁切；
    // 按可用宽度等比缩小，保证完整可见。
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: math,
    );
  }
}

const Set<String> _readerBlockTags = {
  'p',
  'section',
  'div',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'ul',
  'ol',
  'li',
  'table',
  'thead',
  'tbody',
  'tr',
  'td',
  'th',
  'blockquote',
  'pre',
  'figure',
  'figcaption',
  'hr',
  'img',
  'br',
};

Map<String, String> _parseInlineStyle(String? raw) {
  final result = <String, String>{};
  if (raw == null || raw.isEmpty) return result;
  for (final declaration in raw.split(';')) {
    final index = declaration.indexOf(':');
    if (index <= 0) continue;
    final name = declaration.substring(0, index).trim().toLowerCase();
    final value = declaration.substring(index + 1).trim();
    if (name.isEmpty || value.isEmpty) continue;
    result[name] = value;
  }
  return result;
}

bool _isTransparentColor(String value) {
  final lower = value.replaceAll(' ', '').toLowerCase();
  return lower == 'transparent' ||
      lower == 'rgba(0,0,0,0)' ||
      lower == 'rgb(0,0,0,0)' ||
      lower == '#00000000';
}

bool _isBlockishInlineWrapper(dom.Element element) {
  if (element.localName != 'span') return false;
  return element.children.any(
    (child) =>
        _readerBlockTags.contains(child.localName) ||
        _isBlockishInlineWrapper(child),
  );
}

bool _canFlattenSection(dom.Element section) {
  final style = _parseInlineStyle(section.attributes['style']);
  final background = style['background-color'];
  if (background != null && !_isTransparentColor(background)) return false;
  if (section.children.length < 8) return false;
  for (final node in section.nodes) {
    if (node is dom.Text) {
      if (node.text.trim().isNotEmpty) return false;
    } else if (node is dom.Element) {
      if (!_readerBlockTags.contains(node.localName) &&
          !_isBlockishInlineWrapper(node)) {
        return false;
      }
    } else {
      return false;
    }
  }
  return true;
}

/// 把微信文章里包裹整篇内容的多层 `<section>` 拆成一系列顶层段落块。
///
/// 配合 `RenderMode.sliverList` 懒构建：阅读页只解析并布局视口附近的段落，
/// 几百个数学公式不会再在打开时一次性创建，显著降低首帧与滚动开销。
String _prepareReaderHtml(String raw) {
  if (raw.trim().isEmpty || !raw.contains('<section')) return raw;
  try {
    final document = html_parser.parse('<div id="antrss-reader-root">$raw</div>');
    final root = document.querySelector('#antrss-reader-root');
    if (root == null) return raw;
    var changed = false;
    final sections = root
        .querySelectorAll('section')
        .toList()
        .reversed
        .toList();
    for (final section in sections) {
      if (!_canFlattenSection(section)) continue;
      final parent = section.parentNode;
      if (parent == null) continue;
      final wrapperStyle = _parseInlineStyle(section.attributes['style'])
        ..remove('background-color');
      for (final child in section.children.toList()) {
        if (wrapperStyle.isNotEmpty) {
          final merged = <String, String>{
            ...wrapperStyle,
            ..._parseInlineStyle(child.attributes['style']),
          };
          child.attributes['style'] = merged.entries
              .map((entry) => '${entry.key}:${entry.value}')
              .join(';');
        }
        parent.insertBefore(child, section);
      }
      section.remove();
      changed = true;
    }
    return changed ? root.innerHtml : raw;
  } catch (_) {
    return raw;
  }
}
