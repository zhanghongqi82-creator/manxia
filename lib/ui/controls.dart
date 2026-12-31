import 'dart:async';

import 'package:flutter/material.dart';

import 'icons.dart';
import 'panel.dart';
import 'tokens.dart';

/// 胶囊按钮，高 56。主按钮是紫色渐变，次要按钮是浅色块；[danger] 只把字变红。
class PillButton extends StatelessWidget {
  const PillButton(this.text, {required this.onTap, this.primary = true, this.danger = false, this.loading = false, this.width, super.key});
  final String text;
  final VoidCallback? onTap;
  final bool primary, danger;

  /// 正在处理，不能再点；超过 0.3 秒显示加载动画。
  final bool loading;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = primary ? colors.onPrimary : (danger ? colors.danger : colors.text);
    return Semantics(
      button: true,
      enabled: onTap != null,
      container: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: loading ? null : onTap,
        child: Opacity(
          opacity: onTap == null ? .4 : 1,
          child: Container(
            width: width,
            constraints: const BoxConstraints(minHeight: 56, minWidth: AppSpace.touch),
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.m, vertical: AppSpace.s),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: primary ? null : colors.block,
              gradient: primary ? colors.primaryGradient : null,
              shadows: primary ? primaryShadow : null,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: loading
                  ? _ButtonLoading(text, color)
                  : Text(text, textAlign: TextAlign.center, style: AppText.button.copyWith(color: color)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 主按钮下面的紫色影子。
const primaryShadow = [BoxShadow(color: Color(0x5C330F6B), offset: Offset(0, 10), blurRadius: 22)];

/// 圆形的图标按钮。不给 [color] 时是浅色块；给透明色就只剩图标。
class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, {required this.label, required this.onTap, this.color, this.iconColor, this.size = 48, super.key});
  final AppIcons icon;

  /// 读屏时念的名称
  final String label;
  final VoidCallback onTap;
  final Color? color, iconColor;

  /// 画出来多大；点击区不小于 48。
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: size < AppSpace.touch ? AppSpace.touch : size,
          child: Center(
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: color ?? context.colors.block, shape: const CircleBorder()),
              child: AppIcon(icon, size: 24, color: iconColor ?? context.colors.text),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 先还是文字，过一会儿换成加载动画，免得一闪而过。
class _ButtonLoading extends StatefulWidget {
  const _ButtonLoading(this.text, this.color);
  final String text;
  final Color color;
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
      ? LoadingIcon(size: 24, color: widget.color)
      : Text(widget.text, textAlign: TextAlign.center, style: AppText.button.copyWith(color: widget.color));
}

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
      PanelTitle(title),
      if (message != null) ...[
        const SizedBox(height: 6),
        Text(message!, style: AppText.bodyMedium.copyWith(height: 22 / 16, color: context.colors.textSecondary)),
      ],
      if (input != null) ...[const SizedBox(height: AppSpace.s), input!],
      SizedBox(height: input == null ? 28 : AppSpace.m),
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
Future<void> showNotice(BuildContext context, {required String title, String? message}) => showPanel<void>(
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

/// 不能撤销的操作先确认。突出的是“取消”，避免误删；点外面也等于取消。
Future<bool> confirmDanger(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showPanel<bool>(
      context,
      dismissible: true,
      builder: (context) => _DialogBody(
        title: title,
        message: message,
        buttons: [
          PillButton(action, primary: false, danger: true, onTap: () => Navigator.pop(context, true)),
          PillButton('取消', onTap: () => Navigator.pop(context, false)),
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
  final result = await showPanel<({T? value, Object? error})>(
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
Future<String?> askName(BuildContext context, {required String title, required String name}) => showPanel<String>(
  context,
  monster: false,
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
    final colors = context.colors;
    return _DialogBody(
      title: widget.title,
      input: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 52),
            decoration: BoxDecoration(color: colors.block, borderRadius: BorderRadius.circular(AppRadius.input)),
            padding: const EdgeInsets.only(left: AppSpace.l),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onEditingComplete: _save, // 名称为空时不收键盘
                    onChanged: (_) {
                      if (_empty) setState(() => _empty = false);
                    },
                    contextMenuBuilder: _chineseMenu,
                    style: AppText.bodyMedium.copyWith(color: colors.text),
                    cursorColor: colors.accent,
                    decoration: const InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                _ClearButton(onTap: _text.clear),
              ],
            ),
          ),
          if (_empty) ...[
            const SizedBox(height: AppSpace.s),
            Semantics(
              liveRegion: true,
              child: Text('名称不能为空', style: AppText.small.copyWith(color: colors.danger)),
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

class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '清空',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: AppSpace.touch,
        child: Center(child: AppIcon(AppIcons.close, size: 20, color: context.colors.textSecondary)),
      ),
    ),
  );
}

/// 搜索框，有内容时右边有清空按钮。
class SearchField extends StatelessWidget {
  const SearchField({required this.controller, required this.focus, required this.hint, super.key});
  final TextEditingController controller;
  final FocusNode focus;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: focus.requestFocus,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        decoration: BoxDecoration(color: colors.block, borderRadius: BorderRadius.circular(AppRadius.input)),
        padding: const EdgeInsets.only(left: AppSpace.l),
        child: Row(
          children: [
            AppIcon(AppIcons.search, size: 22, color: colors.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focus,
                autofocus: true,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                contextMenuBuilder: _chineseMenu,
                style: AppText.bodyMedium.copyWith(color: colors.text),
                cursorColor: colors.accent,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  hintText: hint,
                  hintMaxLines: 1,
                  hintStyle: AppText.bodyMedium.copyWith(color: colors.textSecondary),
                ),
              ),
            ),
            ListenableBuilder(
              listenable: controller,
              builder: (_, _) => controller.text.isEmpty
                  ? const SizedBox(width: AppSpace.l)
                  : _ClearButton(onTap: controller.clear),
            ),
          ],
        ),
      ),
    );
  }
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
  final overlay = Overlay.of(context, rootOverlay: true);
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
  overlay.insert(entry);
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
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF2B1C55),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [BoxShadow(color: Color(0x590F0526), offset: Offset(0, 10), blurRadius: 24)],
          ),
          padding: EdgeInsets.only(left: AppSpace.xl, right: widget.onUndo == null ? AppSpace.xl : AppSpace.s),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpace.touch),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    widget.text,
                    style: AppText.smallMedium.copyWith(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
                if (widget.onUndo case final undo?)
                  TextButton(
                    style: linkStyle(context).copyWith(
                      foregroundColor: const WidgetStatePropertyAll(AppColors.accent), // 提示条一直是深的
                    ),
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
ButtonStyle linkStyle(BuildContext context) => TextButton.styleFrom(
  minimumSize: const Size(AppSpace.touch, AppSpace.touch),
  padding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
  splashFactory: NoSplash.splashFactory,
  foregroundColor: context.colors.accent,
  textStyle: AppText.smallMedium,
);

/// 旋转的加载图标。
class LoadingIcon extends StatefulWidget {
  const LoadingIcon({this.size = 32, this.color, super.key});
  final double size;
  final Color? color;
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
      child: AppIcon(AppIcons.loading, size: widget.size, color: widget.color ?? context.colors.textSecondary),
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
  Widget build(BuildContext context) {
    final page = context.colors.page;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [page, page.withValues(alpha: dense ? .97 : .92), page.withValues(alpha: 0)],
          stops: [0, dense ? .88 : .8, 1],
        ),
      ),
      child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child),
    );
  }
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
        AppSpace.s,
        MediaQuery.paddingOf(context).top + 6,
        trailing == null ? AppSpace.page : AppSpace.s,
        AppSpace.m,
      ),
      child: Row(
        children: [
          RoundButton(
            AppIcons.back,
            label: '返回',
            color: Colors.transparent,
            onTap: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: AppText.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: AppSpace.s), trailing!],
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

/// 分段按钮，高 48，选中的一段是主色。
class Segments<T> extends StatelessWidget {
  const Segments(this.items, {required this.selected, required this.onChanged, this.width = 64, this.vivid = false, super.key});

  /// 阅读时的面板上用深一档的紫色配白字。
  final bool vivid;

  /// 每一段至少多宽。
  final double width;
  final Map<T, String> items;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      height: AppSpace.touch,
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
      decoration: ShapeDecoration(color: colors.block, shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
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
                    height: 40,
                    constraints: BoxConstraints(minWidth: width),
                    padding: const EdgeInsets.symmetric(horizontal: AppSpace.l),
                    decoration: ShapeDecoration(
                      color: value == selected && vivid ? const Color(0xFF7A48CC) : null,
                      gradient: value == selected && !vivid ? colors.primaryGradient : null,
                      shape: const StadiumBorder(),
                    ),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        text,
                        style: AppText.smallMedium.copyWith(
                          color: value == selected ? (vivid ? Colors.white : colors.onPrimary) : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
