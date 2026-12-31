import 'dart:math';

import 'package:flutter/material.dart';

import '../../novel/decode.dart';
import '../../novel/novel_layout.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/panel.dart';
import '../../ui/sheets.dart';
import '../../ui/tokens.dart';

/// 文字设置（12-35）。改了马上生效，后面不加遮罩。[encoding] 是空时没有“文字编码”那一行。
/// 点了“文字编码”时返回真。
Future<bool> showNovelStyle(
  BuildContext context, {
  required NovelStyle style,
  required String? encoding,
  required ValueChanged<NovelStyle> onChanged,
}) async =>
    await showSheet<bool>(
      context,
      label: '文字设置',
      dim: false,
      builder: (_) => _StylePanel(style, encoding, onChanged),
    ) ??
    false;

class _StylePanel extends StatefulWidget {
  const _StylePanel(this.style, this.encoding, this.onChanged);
  final NovelStyle style;
  final String? encoding;
  final ValueChanged<NovelStyle> onChanged;
  @override
  State<_StylePanel> createState() => _StylePanelState();
}

class _StylePanelState extends State<_StylePanel> {
  late var _style = widget.style;

  void _set(NovelStyle v) {
    if (v == _style) return;
    setState(() => _style = v);
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final at = NovelStyle.sizes.indexOf(_style.size);
    VoidCallback? resize(int step) {
      final i = at + step;
      return i < 0 || i >= NovelStyle.sizes.length ? null : () => _set(_style.copyWith(size: NovelStyle.sizes[i]));
    }

    return SheetFrame(
      color: AppColors.panel,
      padding: EdgeInsets.fromLTRB(0, AppSpace.xxl, 0, Panel.bottomOf(context)),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Title('文字'),
            const SizedBox(height: AppSpace.s),
            _Row(
              '字号',
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SizeButton('A−', '减小字号', resize(-1)),
                  SizedBox(
                    width: 60,
                    child: Semantics(
                      label: '字号 ${_style.size}',
                      excludeSemantics: true,
                      child: Text('${_style.size}', style: AppText.heading, textAlign: TextAlign.center),
                    ),
                  ),
                  _SizeButton('A+', '加大字号', resize(1)),
                ],
              ),
            ),
            _Row(
              '行距',
              Segments(
                {for (final v in NovelSpacing.values) v: v.label},
                vivid: true,
                width: 50,
                selected: _style.spacing,
                onChanged: (v) => _set(_style.copyWith(spacing: v)),
              ),
            ),
            _Row(
              '背景',
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final v in NovelPaper.values)
                    _PaperDot(
                      v,
                      selected: v == _style.paper,
                      onTap: () => _set(_style.copyWith(paper: v)),
                    ),
                ],
              ),
            ),
            _Row(
              '翻页',
              Segments(
                const {false: '左右翻页', true: '上下滚动'},
                vivid: true,
                selected: _style.scroll,
                onChanged: (v) => _set(_style.copyWith(scroll: v)),
              ),
            ),
            if (widget.encoding case final encoding?)
              Semantics(
                container: true,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.pop(context, true),
                  child: _Row(
                    '文字编码',
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(encoding, style: AppText.smallMedium.copyWith(color: AppColors.textOnGlass)),
                        const AppIcon(AppIcons.forward, size: 24, color: AppColors.textOnGlass),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxl),
    child: PanelTitle(text),
  );
}

/// 左边名称、右边控件；字太大放不下时，控件换到下一行。
class _Row extends StatelessWidget {
  const _Row(this.title, this.control);
  final String title;
  final Widget control;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxl),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(title, style: AppText.bodyMedium),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: FittedBox(fit: BoxFit.scaleDown, child: control), // 屏幕窄时缩一点
          ),
        ],
      ),
    ),
  );
}

class _SizeButton extends StatelessWidget {
  const _SizeButton(this.text, this.label, this.onTap);
  final String text, label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: SizedBox.square(
          dimension: AppSpace.touch,
          child: Center(
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: const ShapeDecoration(color: AppColors.secondaryButton, shape: CircleBorder()),
              child: Text(text, style: AppText.bodyMedium, textScaler: TextScaler.noScaling),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 当前的背景大一号、带勾，不画圈（12-35）。
class _PaperDot extends StatelessWidget {
  const _PaperDot(this.paper, {required this.selected, required this.onTap});
  final NovelPaper paper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '${paper.label}色背景',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: AppSpace.touch,
        child: Center(
          child: AnimatedContainer(
            duration: motion(context, 150),
            width: selected ? 48 : 36,
            height: selected ? 48 : 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: paper.background, shape: BoxShape.circle),
            child: selected
                ? AppIcon(AppIcons.done, size: 22, color: paper.text)
                : Text(
                    '文',
                    textScaler: TextScaler.noScaling,
                    style: AppText.smallMedium.copyWith(color: paper.text),
                  ),
          ),
        ),
      ),
    ),
  );
}

/// 换文字编码（12-38）。选了马上重新显示，面板不关；[onChoose] 完成前不能再选。
Future<void> showNovelEncoding(
  BuildContext context, {
  required TextCode auto,
  required TextCode? chosen,
  required Future<bool> Function(TextCode?) onChoose,
}) => showSheet(context, label: '文字编码', dim: false, builder: (_) => _EncodingPanel(auto, chosen, onChoose));

class _EncodingPanel extends StatefulWidget {
  const _EncodingPanel(this.auto, this.chosen, this.onChoose);
  final TextCode auto;
  final TextCode? chosen;
  final Future<bool> Function(TextCode?) onChoose;
  @override
  State<_EncodingPanel> createState() => _EncodingPanelState();
}

class _EncodingPanelState extends State<_EncodingPanel> {
  late var _chosen = widget.chosen;
  var _busy = false;

  Future<void> _choose(TextCode? v) async {
    if (_busy || v == _chosen) return;
    final old = _chosen;
    setState(() {
      _chosen = v;
      _busy = true;
    });
    final ok = await widget.onChoose(v);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _chosen = old;
    });
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    color: AppColors.panel,
    padding: EdgeInsets.fromLTRB(0, AppSpace.xxl, 0, Panel.bottomOf(context)),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Title('文字编码'),
          const SizedBox(height: 14),
          for (final v in <TextCode?>[null, ...TextCode.choices])
            OptionRow(
              v?.label ?? '自动（${widget.auto.label}）',
              vivid: true,
              selected: v == _chosen,
              onTap: () => _choose(v),
            ),
        ],
      ),
    ),
  );
}

final _word = RegExp(
  r'^\s*(?:[\[［〔【(（]\s*[0-9０-９一二三四五六七八九十]+\s*[\]］〕】)）]|[①-⑳]|[0-9０-９]+[.．、])?\s*'
  r'([^\s：:，。、；？！]{2,10})\s*[：:]\s*([^/\s][\s\S]*)$',
);

final _plain = RegExp(r'^注释?[0-9０-９一二三四五六七八九十]*$');

/// 注释常写成“赵千里：南宋画家”。取出被注的词当标题，不是这样写的，标题就是“注释”。
({String title, String text}) splitNote(String note) {
  final m = _word.firstMatch(note);
  return m == null || _plain.hasMatch(m[1]!) ? (title: '注释', text: note) : (title: m[1]!, text: m[2]!);
}

/// 注释（12-43）。很长时最高到屏幕六成，里面可以滚动。
Future<void> showNote(BuildContext context, String note) => showSheet(
  context,
  label: '注释',
  builder: (context) {
    final (:title, :text) = splitNote(note);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .6),
      child: SheetFrame(
        color: AppColors.panel,
        padding: const EdgeInsets.fromLTRB(AppSpace.xxl, 28, AppSpace.xxl, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelTitle(title),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: max(AppSpace.xxxl, Panel.bottomOf(context))),
                child: Text(text, style: AppText.body.copyWith(color: AppColors.textOnGlass)),
              ),
            ),
          ],
        ),
      ),
    );
  },
);
