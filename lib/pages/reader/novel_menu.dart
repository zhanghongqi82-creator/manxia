import 'dart:math';

import 'package:flutter/material.dart';

import '../../ui/icons.dart';
import '../../ui/monster.dart';
import '../../ui/tokens.dart';
import 'reader_menu.dart';

/// 看小说时的菜单（12-34、12-36、12-37）。没有页面画面，进度条是一条粗线，眼睛骑在当前位置上。
class NovelMenu extends StatelessWidget {
  const NovelMenu({
    required this.visible,
    required this.title,
    required this.info,
    required this.controls,
    required this.onTouch,
    required this.onDrag,
    required this.onSeek,
    required this.onChapter,
    required this.onChapters,
    required this.onStyle,
    this.skin = MenuSkin.dark,
    super.key,
  });
  final bool visible;
  final String title;

  /// 小说还没打开时是空的。
  final ReaderInfo? info;
  final MenuControls controls;
  final VoidCallback onTouch;

  /// 拖动时只改数字，松手才跳。
  final ValueChanged<int> onDrag, onSeek, onChapter;
  final VoidCallback onChapters, onStyle;
  final MenuSkin skin;

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    VoidCallback? to(int? chapter) => chapter == null ? null : () => onChapter(chapter);
    return MenuFrame(
      visible: visible,
      title: title,
      subtitle: info == null ? null : (info.single ? '看到 ${info.now}' : info.chapter),
      controls: controls,
      onTouch: onTouch,
      skin: skin,
      radius: 36,
      bar: info == null
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 18, 10),
              child: Row(
                children: [
                  _number(info.now, skin.text, Alignment.centerLeft),
                  Expanded(
                    child: PageSlider(info, skin: skin, onDrag: onDrag, onSeek: onSeek),
                  ),
                  _number(info.total, skin.quiet, Alignment.centerRight),
                ],
              ),
            ),
      actions: [
        if (info != null) ...[
          if (!info.single) MenuAction(AppIcons.previousChapter, '上一章', to(info.previous)),
          info.single
              ? MenuAction(AppIcons.bookmarked, '书签', onChapters)
              : MenuAction(AppIcons.chapters, '目录', onChapters),
          MenuAction(AppIcons.letters, '文字', onStyle),
          if (!info.single) MenuAction(AppIcons.nextChapter, '下一章', to(info.next)),
        ],
      ],
    );
  }

  /// 数字变长变短时进度条不跟着动。
  Widget _number(String text, Color color, Alignment side) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 44),
    child: Align(
      alignment: side,
      widthFactor: 1,
      heightFactor: 1,
      child: Text(text, style: AppText.smallMedium.copyWith(color: color), maxLines: 1),
    ),
  );
}

/// 只管当前这一章；只有一页时不能拖。
class PageSlider extends StatelessWidget {
  const PageSlider(this.info, {required this.skin, required this.onDrag, required this.onSeek, super.key});
  final ReaderInfo info;
  final MenuSkin skin;
  final ValueChanged<int> onDrag, onSeek;

  static const _eyes = 44.0;

  @override
  Widget build(BuildContext context) {
    final pages = info.pages, last = max(1, pages - 1), alone = pages < 2;
    int at(double v) => (v * last).round();
    Widget line(Color color, [double? width]) => Container(
      width: width,
      height: 12,
      decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
    );
    return SlideArea(
      value: alone ? 1 : (info.page / last).clamp(0, 1),
      label: '本章进度',
      text: (v) => info.percent ? ReaderInfo.percentOf(at(v)) : '第 ${at(v) + 1} 页，共 $pages 页',
      step: info.percent ? .05 : 1 / last,
      inset: _eyes / 2,
      onDrag: alone ? null : (v) => onDrag(at(v)),
      onEnd: (v) => onSeek(at(v)),
      builder: (x) => SizedBox(
        height: AppSpace.touch,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(left: 0, right: 0, top: 18, child: line(skin.block)),
            Positioned(left: 0, top: 18, child: line(skin.fill, x)),
            // 拖动时眼睛大一点，看得出抓住了
            Positioned(
              left: x - _eyes / 2,
              top: -4,
              child: AnimatedScale(
                scale: info.dragging ? 1.25 : 1,
                alignment: Alignment.bottomCenter,
                duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 120),
                child: const ExcludeSemantics(child: LookingEyes(width: _eyes)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
