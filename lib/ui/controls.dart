import 'dart:async';

import 'package:flutter/material.dart';

import 'glass.dart';
import 'icons.dart';
import 'tokens.dart';

/// 胶囊按钮，高 48。主按钮用强调色，次要按钮用半透明白。
class PillButton extends StatelessWidget {
  const PillButton(this.text, {required this.onTap, this.primary = true, this.danger = false, this.loading = false, this.width, super.key});
  final String text;
  final VoidCallback? onTap;
  final bool primary, danger;

  /// 正在处理，不能再点；超过 0.3 秒显示加载动画。
  final bool loading;
  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppSpace.touch, AppSpace.touch),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
        backgroundColor: danger ? AppColors.danger : (primary ? AppColors.accent : AppColors.secondaryButton),
        foregroundColor: danger ? AppColors.onDanger : (primary ? AppColors.onAccent : AppColors.text),
        shape: const StadiumBorder(),
        textStyle: AppText.bodyMedium,
        elevation: 0,
      ),
      onPressed: loading ? () {} : onTap,
      child: loading ? _ButtonLoading(text) : Text(text, textAlign: TextAlign.center),
    ),
  );
}

/// 先还是文字，过一会儿换成加载动画，免得一闪而过。
class _ButtonLoading extends StatefulWidget {
  const _ButtonLoading(this.text);
  final String text;
  @override
  State<_ButtonLoading> createState() => _ButtonLoadingState();
}

class _ButtonLoadingState extends State<_ButtonLoading> {
  var _show = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 300), () => setState(() => _show = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _show
      ? const LoadingIcon(size: 24, color: AppColors.onAccent)
      : Text(widget.text, textAlign: TextAlign.center);
}

/// 弹窗的外形。键盘弹出时往上让，放不下时可以滚动。
Future<T?> _showDialog<T>(BuildContext context, {required WidgetBuilder builder, bool dismissible = false}) =>
    showGeneralDialog<T>(
      context: context,
      barrierColor: AppColors.scrim,
      barrierDismissible: dismissible,
      barrierLabel: '关闭',
      transitionDuration: motion(context, 200),
      pageBuilder: (context, _, _) => AnimatedPadding(
        duration: motion(context, 150),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxxl, vertical: AppSpace.l),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 326),
                child: Material(
                  type: MaterialType.transparency,
                  child: AppGlass(
                    tone: GlassTone.regular,
                    padding: const EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.xxl, AppSpace.xl, AppSpace.xl),
                    child: builder(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

class _DialogBody extends StatelessWidget {
  const _DialogBody({required this.title, this.message, this.input, required this.buttons});
  final String title;
  final String? message;
  final Widget? input;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: AppText.title, maxLines: 3, overflow: TextOverflow.ellipsis),
      if (message != null) ...[
        const SizedBox(height: AppSpace.s),
        Text(message!, style: AppText.small.copyWith(color: AppColors.textOnGlass)),
      ],
      if (input != null) ...[const SizedBox(height: AppSpace.xxl), input!],
      const SizedBox(height: AppSpace.xxl),
      ButtonRow(buttons),
    ],
  );
}

/// 一排等宽的按钮，主要的在右。字很大时改成上下排，主要的在上。
class ButtonRow extends StatelessWidget {
  const ButtonRow(this.buttons, {super.key});
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 15
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.m, children: [...buttons.reversed])
      : Row(
          spacing: AppSpace.m,
          children: [for (final b in buttons) Expanded(child: b)],
        );
}

/// 只有一个按钮的弹窗，点外面不关闭。
Future<void> showNotice(BuildContext context, {required String title, String? message}) => _showDialog<void>(
  context,
  builder: (context) => PopScope(
    canPop: false,
    child: _DialogBody(
      title: title,
      message: message,
      buttons: [PillButton('知道了', onTap: () => Navigator.pop(context))],
    ),
  ),
);

/// 不能撤销的操作先确认。点外面等于取消。
Future<bool> confirmDanger(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await _showDialog<bool>(
      context,
      dismissible: true,
      builder: (context) => _DialogBody(
        title: title,
        message: message,
        buttons: [
          PillButton('取消', primary: false, onTap: () => Navigator.pop(context, false)),
          PillButton(action, danger: true, onTap: () => Navigator.pop(context, true)),
        ],
      ),
    ) ??
    false;

/// 先确认再处理，处理完才关掉。取消时返回空，处理中报的错往外抛。
Future<T?> confirmAndRun<T extends Object>(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  required Future<T> Function() run,
}) async {
  final result = await _showDialog<({T? value, Object? error})>(
    context,
    builder: (_) => _RunDialog<T>(title: title, message: message, action: action, run: run),
  );
  if (result?.error case final e?) throw e;
  return result?.value;
}

class _RunDialog<T extends Object> extends StatefulWidget {
  const _RunDialog({required this.title, required this.message, required this.action, required this.run});
  final String title, message, action;
  final Future<T> Function() run;
  @override
  State<_RunDialog<T>> createState() => _RunDialogState<T>();
}

class _RunDialogState<T extends Object> extends State<_RunDialog<T>> {
  var _running = false;

  Future<void> _run() async {
    setState(() => _running = true);
    T? value;
    Object? error;
    try {
      value = await widget.run();
    } on Object catch (e) {
      error = e; // 由打开弹窗的地方处理
    }
    if (mounted) Navigator.pop(context, (value: value, error: error));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_running,
    child: _DialogBody(
      title: widget.title,
      message: widget.message,
      buttons: [
        PillButton('取消', primary: false, onTap: _running ? () {} : () => Navigator.pop(context)),
        PillButton(widget.action, loading: _running, onTap: _run),
      ],
    ),
  );
}

/// 改名。取消时返回空；点外面不关闭，防止误丢输入。
Future<String?> askName(BuildContext context, {required String title, required String name}) => _showDialog<String>(
  context,
  builder: (_) => _NameDialog(title: title, name: name),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.name});
  final String title, name;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);
  var _empty = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final name = _text.text.trim();
    name.isEmpty ? setState(() => _empty = true) : Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.input),
      borderSide: BorderSide(color: _empty ? AppColors.danger : AppColors.accent, width: 2),
    );
    return _DialogBody(
      title: widget.title,
      input: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _text,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onEditingComplete: _save, // 名称为空时不收键盘
            onChanged: (_) {
              if (_empty) setState(() => _empty = false);
            },
            contextMenuBuilder: _chineseMenu,
            style: AppText.body.copyWith(color: AppColors.text),
            cursorColor: AppColors.accent,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: AppColors.selected,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              enabledBorder: border,
              focusedBorder: border,
            ),
          ),
          if (_empty) ...[
            const SizedBox(height: AppSpace.s),
            Semantics(
              liveRegion: true,
              child: Text('名称不能为空', style: AppText.small.copyWith(color: AppColors.danger)),
            ),
          ],
        ],
      ),
      buttons: [
        PillButton('取消', primary: false, onTap: () => Navigator.pop(context)),
        PillButton('保存', onTap: _save),
      ],
    );
  }
}

/// 搜索框。有内容或正在输入时有描边和清空按钮。
class SearchField extends StatelessWidget {
  const SearchField({required this.controller, required this.focus, required this.hint, super.key});
  final TextEditingController controller;
  final FocusNode focus;
  final String hint;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, focus]),
    builder: (context, _) {
      final filled = controller.text.isNotEmpty;
      final color = filled || focus.hasFocus ? AppColors.text : AppColors.textSecondary;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: focus.requestFocus,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppSpace.touch),
          decoration: const ShapeDecoration(color: AppColors.surface, shape: StadiumBorder()),
          // 不能时有时无：层数一变，输入框会重建，键盘就断开了
          foregroundDecoration: ShapeDecoration(
            shape: StadiumBorder(
              side: BorderSide(
                color: filled || focus.hasFocus ? AppColors.accent : Colors.transparent,
                width: 1.5,
              ),
            ),
          ),
          padding: const EdgeInsets.only(left: AppSpace.l),
          child: Row(
            children: [
              AppIcon(AppIcons.search, size: 20, color: color),
              const SizedBox(width: AppSpace.s),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focus,
                  textInputAction: TextInputAction.search,
                  autocorrect: false,
                  contextMenuBuilder: _chineseMenu,
                  style: AppText.body.copyWith(color: AppColors.text),
                  cursorColor: AppColors.accent,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: AppSpace.m),
                    hintText: hint,
                    hintMaxLines: 1,
                    hintStyle: AppText.body.copyWith(color: AppColors.textSecondary),
                  ),
                ),
              ),
              if (!filled)
                const SizedBox(width: AppSpace.l)
              else
                Semantics(
                  button: true,
                  label: '清空',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      controller.clear();
                      focus.unfocus();
                    },
                    child: const SizedBox.square(
                      dimension: AppSpace.touch,
                      child: Center(child: AppIcon(AppIcons.close, size: 20, color: AppColors.textSecondary)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// 没装语言包时，Flutter 的复制粘贴菜单是英文的。
Widget _chineseMenu(BuildContext context, EditableTextState field) => AdaptiveTextSelectionToolbar.buttonItems(
  anchors: field.contextMenuAnchors,
  buttonItems: [
    for (final i in field.contextMenuButtonItems)
      i.copyWith(
        label: switch (i.type) {
          ContextMenuButtonType.cut => '剪切',
          ContextMenuButtonType.copy => '复制',
          ContextMenuButtonType.paste => '粘贴',
          ContextMenuButtonType.selectAll => '全选',
          ContextMenuButtonType.delete => '删除',
          ContextMenuButtonType.lookUp => '查询',
          ContextMenuButtonType.searchWeb => '搜索网页',
          ContextMenuButtonType.share => '分享',
          ContextMenuButtonType.liveTextInput => '扫描文本',
          ContextMenuButtonType.custom => i.label,
        },
      ),
  ],
);

OverlayEntry? _toast;

/// 底部的轻提示，约 2 秒后消失，不挡点击。新的会顶掉旧的。
/// 给了 [onUndo] 就带“撤销”，停留 5 秒。
void showToast(BuildContext context, String text, {double bottom = 56, VoidCallback? onUndo}) {
  _toast?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => Positioned(
      left: AppSpace.page,
      right: AppSpace.page,
      bottom: bottom,
      child: IgnorePointer(
        ignoring: onUndo == null,
        child: _ToastBody(
          text,
          onUndo: onUndo,
          onDone: () {
            if (_toast == entry) {
              entry.remove();
              _toast = null;
            }
          },
        ),
      ),
    ),
  );
  _toast = entry;
  Overlay.of(context, rootOverlay: true).insert(entry);
}

class _ToastBody extends StatefulWidget {
  const _ToastBody(this.text, {required this.onDone, this.onUndo});
  final String text;
  final VoidCallback? onUndo;
  final VoidCallback onDone;
  @override
  State<_ToastBody> createState() => _ToastBodyState();
}

class _ToastBodyState extends State<_ToastBody> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration(seconds: widget.onUndo == null ? 2 : 5), widget.onDone);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Center(
      child: Material(
        type: MaterialType.transparency,
        child: AppGlass(
          radius: 24,
          padding: EdgeInsets.only(left: AppSpace.xl, right: widget.onUndo == null ? AppSpace.xl : AppSpace.s),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 160, minHeight: AppSpace.touch),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(widget.text, style: AppText.small, textAlign: TextAlign.center),
                ),
                if (widget.onUndo case final undo?)
                  TextButton(
                    style: linkStyle,
                    onPressed: () {
                      undo();
                      widget.onDone();
                    },
                    child: const Text('撤销'),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// 只有字的按钮，点击区不小于 48。
final linkStyle = TextButton.styleFrom(
  minimumSize: const Size(AppSpace.touch, AppSpace.touch),
  padding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
  splashFactory: NoSplash.splashFactory,
  foregroundColor: AppColors.accent,
  textStyle: AppText.smallMedium,
);

/// 旋转的加载图标。
class LoadingIcon extends StatefulWidget {
  const LoadingIcon({this.size = 32, this.color = AppColors.textSecondary, super.key});
  final double size;
  final Color color;
  @override
  State<LoadingIcon> createState() => _LoadingIconState();
}

class _LoadingIconState extends State<LoadingIcon> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '正在加载',
    child: RotationTransition(
      turns: _turn,
      child: AppIcon(AppIcons.loading, size: widget.size, color: widget.color),
    ),
  );
}

/// 系统开启“减弱动态效果”时直接切换。
Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

/// 页面顶部的渐暗，内容从下面滚过时，标题和状态栏仍看得清。
/// 高度固定，所以里面的字最多放大到 1.5 倍。
class TopShade extends StatelessWidget {
  const TopShade({required this.child, this.dense = false, super.key});
  final Widget child;

  /// 下面是一排排小字时，遮得更严，免得和标题叠在一起。
  final bool dense;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [const Color(0xF7111315), Color(dense ? 0xF7111315 : 0xD6111315), const Color(0x00111315)],
        stops: [0, dense ? .88 : .62, 1],
      ),
    ),
    child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.5, child: child),
  );
}

/// 返回按钮、标题，右边可以再放一个按钮。
class PageTopBar extends StatelessWidget {
  const PageTopBar({required this.title, this.trailing, this.dense = false, super.key});
  final String title;
  final bool dense;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => TopShade(
    dense: dense,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.l,
        MediaQuery.paddingOf(context).top + AppSpace.xs,
        trailing == null ? AppSpace.page : AppSpace.l,
        AppSpace.s,
      ),
      child: Row(
        children: [
          AppGlassIconButton(
            icon: const AppIcon(AppIcons.back),
            label: '返回',
            tone: GlassTone.regular,
            onTap: () => Navigator.maybePop(context),
          ),
          const SizedBox(width: AppSpace.m),
          Expanded(child: Text(title, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (trailing != null) ...[const SizedBox(width: AppSpace.m), trailing!],
        ],
      ),
    ),
  );
}

String formatSize(int bytes) {
  const mb = 1 << 20, gb = 1 << 30;
  if (bytes <= 0) return '0 MB';
  if (bytes < mb) return '不到 1 MB';
  if (bytes < 1000 * mb) return '${(bytes / mb).round()} MB';
  return '${(bytes / gb).toStringAsFixed(1)} GB';
}

/// 分段按钮。画出来高 36，点击区高 48。
class Segments<T> extends StatelessWidget {
  const Segments(this.items, {required this.selected, required this.onChanged, this.width = 56, super.key});

  /// 每一段至少多宽。
  final double width;
  final Map<T, String> items;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: AppSpace.touch,
    child: Stack(
      children: [
        const Positioned.fill(
          top: 2,
          bottom: 2,
          child: DecoratedBox(
            decoration: ShapeDecoration(color: AppColors.secondaryButton, shape: StadiumBorder()),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: AppSpace.xs),
            for (final MapEntry(key: value, value: text) in items.entries)
              Semantics(
                button: true,
                selected: value == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(value),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      height: 36,
                      constraints: BoxConstraints(minWidth: width),
                      padding: const EdgeInsets.symmetric(horizontal: AppSpace.l),
                      decoration: ShapeDecoration(
                        color: value == selected ? AppColors.accent.withValues(alpha: .92) : null,
                        shape: const StadiumBorder(),
                      ),
                      child: Center(
                        widthFactor: 1,
                        child: Text(
                          text,
                          style: AppText.smallMedium.copyWith(
                            color: value == selected ? AppColors.onAccent : AppColors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: AppSpace.xs),
          ],
        ),
      ],
    ),
  );
}
