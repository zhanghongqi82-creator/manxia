import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/db.dart';
import '../../data/library.dart';
import '../../platform/screen.dart';
import '../../ui/controls.dart';
import 'reader_menu.dart';

/// 漫画和小说阅读器共用：屏幕常亮、亮度、音量键翻页、菜单的显示和收起。
mixin ReaderDevice<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final Library library = ref.read(libraryProvider);
  late final Screen _screen;
  var menu = true;
  Timer? _autoHide;

  double? _brightness; // 空是跟随系统
  double _phoneBrightness = .5;
  var _volumeKeys = false, _keysOn = false, _panel = false;

  double get shownBrightness => _brightness ?? _phoneBrightness;
  bool get followPhone => _brightness == null;

  /// 内容已经打开，可以翻页。
  bool get ready;

  Book get book;

  /// 在 build 里取，加上或取消后画面会跟着变。
  List<Bookmark> watchBookmarks() => ref.watch(bookmarksProvider(book.id)).value ?? const [];

  Future<void> saveBookmark(Future<void> Function() change) async {
    try {
      await change();
    } on Exception {
      if (mounted) showToast(context, '没有保存，请重试');
    }
  }

  /// 音量键：1 是往后，-1 是往前。
  void step(int step);

  @override
  void initState() {
    super.initState();
    _screen = ref.read(screenProvider); // 离开时还要用，那时已经不能再取
    unawaited(WakelockPlus.enable()); // REQ-阅读-012
    unawaited(_loadOptions());
  }

  @override
  void dispose() {
    unawaited(_screen.setBrightness(null));
    if (_keysOn) unawaited(_screen.setVolumeKeys(null));
    _autoHide?.cancel();
    unawaited(WakelockPlus.disable());
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final (brightness, keys) = await (library.brightness, library.volumeKeys).wait;
    if (!mounted) return;
    _volumeKeys = keys;
    _brightness = brightness;
    if (brightness != null) unawaited(_screen.setBrightness(brightness));
    syncKeys();
  }

  /// 菜单或面板开着时，音量键照常调音量。
  void syncKeys() {
    final on = _volumeKeys && !menu && !_panel && ready;
    if (on == _keysOn) return;
    _keysOn = on;
    unawaited(_screen.setVolumeKeys(on ? _onKey : null));
  }

  void _onKey(int v) {
    if (mounted && _keysOn) step(v);
  }

  Future<void> readPhoneBrightness() async {
    final v = await _screen.brightness();
    if (v != null && mounted) setState(() => _phoneBrightness = v.clamp(0, 1).toDouble());
  }

  void setBrightness(double? v, {required bool save}) {
    setState(() => _brightness = v);
    unawaited(_screen.setBrightness(v));
    if (save) unawaited(library.setBrightness(v));
    if (v == null) unawaited(readPhoneBrightness());
  }

  MenuControls menuControls({required bool bookmarked, required VoidCallback onBookmark}) => (
    bookmarked: bookmarked,
    onBookmark: onBookmark,
    brightness: shownBrightness,
    followPhone: followPhone,
    onBrightnessOpen: readPhoneBrightness,
    onBrightness: setBrightness,
  );

  void setMenu(bool show) {
    _autoHide?.cancel();
    if (!mounted || show == menu) return;
    setState(() => menu = show);
    syncKeys();
    SystemChrome.setEnabledSystemUIMode(show ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
  }

  /// 只有刚打开这一次会自动收起（DD-021）。
  void hideMenuSoon() => _autoHide = Timer(const Duration(seconds: 2), () => setMenu(false));
  void keepMenu() => _autoHide?.cancel();

  /// 收起菜单再打开面板。
  Future<R> withPanel<R>(Future<R> Function() open) async {
    setMenu(false);
    _panel = true;
    syncKeys();
    try {
      return await open();
    } finally {
      _panel = false;
      if (mounted) syncKeys();
    }
  }
}
