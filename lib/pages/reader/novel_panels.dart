import 'package:flutter/material.dart';

import '../../novel/decode.dart';
import '../../novel/novel_layout.dart';
import '../../ui/controls.dart';
import '../../ui/sheets.dart';
import '../../ui/tokens.dart';

/// 文字设置（10-07）。改了马上生效，后面不加遮罩。[encoding] 是空时没有“文字编码”那一行。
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
      solid: true,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppSpace.m),
            const Text('文字', style: AppText.title),
            const SizedBox(height: AppSpace.l),
            _Row(
              '字号',
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SizeButton('A−', '减小字号', resize(-1)),
                  SizedBox(
                    width: 48,
                    child: Semantics(
                      label: '字号 ${_style.size}',
                      excludeSemantics: true,
                      child: Text('${_style.size}', style: AppText.bodyMedium, textAlign: TextAlign.center),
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
                    _PaperDot(v, selected: v == _style.paper, onTap: () => _set(_style.copyWith(paper: v))),
                ],
              ),
            ),
            _Row(
              '翻页',
              Segments(
                const {false: '左右翻页', true: '上下滚动'},
                selected: _style.scroll,
                onChanged: (v) => _set(_style.copyWith(scroll: v)),
              ),
            ),
            if (widget.encoding case final encoding?)
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3, // 再大，最窄的屏幕放不下右边的说明
                child: ListRow(
                  '文字编码',
                  note: encoding,
                  arrow: true,
                  onTap: () => Navigator.pop(context, true),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 左边名称、右边控件；字太大放不下时，控件换到下一行。
class _Row extends StatelessWidget {
  const _Row(this.title, this.control);
  final String title;
  final Widget control;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppSpace.l, right: AppSpace.l, bottom: AppSpace.xs),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(title, style: AppText.body),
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
      child: SizedBox(
        width: 64,
        height: AppSpace.touch,
        child: Center(
          child: Container(
            height: 36,
            alignment: Alignment.center,
            decoration: const ShapeDecoration(color: AppColors.secondaryButton, shape: StadiumBorder()),
            child: Opacity(opacity: onTap == null ? .4 : 1, child: Text(text, style: AppText.bodyMedium)),
          ),
        ),
      ),
    ),
  );
}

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
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: paper.background,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppColors.accent : const Color(0x42FFFFFF),
                width: selected ? 3 : 1,
              ),
            ),
            child: Text(
              '文',
              textScaler: TextScaler.noScaling,
              style: AppText.small.copyWith(color: paper.text),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 换文字编码（10-10）。选了马上重新显示，面板不关；[onChoose] 完成前不能再选。
Future<void> showNovelEncoding(
  BuildContext context, {
  required TextCode auto,
  required TextCode? chosen,
  required Future<bool> Function(TextCode?) onChoose,
}) => showSheet(
  context,
  label: '文字编码',
  dim: false,
  builder: (_) => _EncodingPanel(auto, chosen, onChoose),
);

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
    solid: true,
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.m),
          const Text('文字编码', style: AppText.title),
          const SizedBox(height: AppSpace.m),
          for (final v in <TextCode?>[null, ...TextCode.choices]) ...[
            const SizedBox(height: AppSpace.xs),
            ListRow(v?.label ?? '自动（${widget.auto.label}）', selected: v == _chosen, onTap: () => _choose(v)),
          ],
        ],
      ),
    ),
  );
}

/// 注释（11-04）。很长时最高到屏幕六成，里面可以滚动。
Future<void> showNote(BuildContext context, String text) => showSheet(
  context,
  label: '注释',
  builder: (context) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .6),
    child: SheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.m),
          const Text('注释', style: AppText.title),
          const SizedBox(height: AppSpace.l),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: AppSpace.m),
              child: Text(text, style: AppText.body),
            ),
          ),
        ],
      ),
    ),
  ),
);
