import 'package:flutter/material.dart';

import '../../ui/icons.dart';
import 'reader_menu.dart';
import 'thumb_strip.dart';

/// 看漫画时的菜单（12-07、12-08、12-25、12-26、12-30）。
class ComicMenu extends StatefulWidget {
  const ComicMenu({
    required this.visible,
    required this.title,
    required this.info,
    required this.thumbs,
    required this.controls,
    required this.onTouch,
    required this.onSeek,
    required this.onChapter,
    required this.onChapters,
    required this.onMode,
    super.key,
  });
  final bool visible;
  final String title;

  /// 漫画还没打开时，这两项是空的，只显示顶栏。
  final ReaderInfo? info;
  final ThumbLoader? thumbs;
  final MenuControls controls;
  final VoidCallback onTouch;
  final ValueChanged<int> onSeek, onChapter;
  final VoidCallback onChapters, onMode;

  /// 底栏的高度，提示条要让开它。
  static const height = 176.0;

  @override
  State<ComicMenu> createState() => _ComicMenuState();
}

class _ComicMenuState extends State<ComicMenu> {
  var _seeking = false;

  @override
  void didUpdateWidget(ComicMenu old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _seeking = false;
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info, thumbs = widget.thumbs;
    VoidCallback? to(int? chapter) => chapter == null ? null : () => widget.onChapter(chapter);
    return MenuFrame(
      visible: widget.visible,
      title: widget.title,
      subtitle: info == null ? null : (info.single ? info.bubble : info.chapter),
      controls: widget.controls,
      onTouch: widget.onTouch,
      seeking: _seeking,
      bar: info == null || thumbs == null
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
              child: ThumbStrip(
                loader: thumbs,
                page: info.page,
                onTouch: widget.onTouch,
                onSeek: widget.onSeek,
                onDragging: (v) => setState(() => _seeking = v),
              ),
            ),
      actions: [
        if (info != null) ...[
          MenuAction(AppIcons.previousChapter, '上一章', to(info.previous)),
          info.single
              ? MenuAction(AppIcons.bookmarked, '书签', widget.onChapters)
              : MenuAction(AppIcons.chapters, '目录', widget.onChapters),
          info.scroll
              ? MenuAction(AppIcons.scroll, '上下滚动', widget.onMode)
              : MenuAction(AppIcons.paged, '左右翻页', widget.onMode),
          MenuAction(AppIcons.nextChapter, '下一章', to(info.next)),
        ],
      ],
    );
  }
}
