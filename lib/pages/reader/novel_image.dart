import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../comic/image_size.dart';
import '../../novel/epub_book.dart';
import '../../novel/epub_text.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/tokens.dart';
import 'page_parts.dart';
import 'reader_menu.dart';
import 'zoom.dart';

/// EPUB 里的一张图，按要显示的宽度解码，省内存。
@immutable
class BookImageProvider extends ImageProvider<BookImageProvider> {
  const BookImageProvider(this.book, this.path, this.width);
  final EpubBook book;
  final String path;

  /// 解码成多少像素宽；原图没有这么宽时用原图。
  final int width;

  @override
  Future<BookImageProvider> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(BookImageProvider key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1);

  Future<ui.Codec> _load(BookImageProvider key, ImageDecoderCallback decode) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(await book.image(path));
      return await decode(buffer, getTargetSize: (w, h) => ui.TargetImageSize(width: min(w, width)));
    } on Object {
      // 失败的不留在缓存里，下次再试
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is BookImageProvider && identical(other.book, book) && other.path == path && other.width == width;
  @override
  int get hashCode => Object.hash(book, path, width);
}

/// 插图全屏（11-02）。双指放大，双击在适应屏幕和 2 倍之间切换。
class NovelImagePage extends StatefulWidget {
  const NovelImagePage(this.book, this.picture, {super.key});
  final EpubBook book;
  final BookPicture picture;

  static Route<void> route(BuildContext context, EpubBook book, BookPicture picture) => PageRouteBuilder(
    transitionDuration: motion(context, 200),
    reverseTransitionDuration: motion(context, 200),
    pageBuilder: (_, _, _) => DarkScope(child: NovelImagePage(book, picture)),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );

  @override
  State<NovelImagePage> createState() => _NovelImagePageState();
}

class _NovelImagePageState extends State<NovelImagePage> {
  var _zoom = Zoom.none;
  var _size = Size.zero;
  var _tries = 0;

  PageSize get _picture => widget.picture.size!;

  /// 刚好放进屏幕时的大小。
  Size get _fitted {
    final w = min(_size.width, _size.height / _picture.ratio);
    return Size(w, w * _picture.ratio);
  }

  Offset _bounds(double scale) {
    final f = _fitted * scale;
    return Offset(max(0, (f.width - _size.width) / 2), max(0, (f.height - _size.height) / 2));
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
    child: Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, box) {
          if (box.biggest != _size) {
            _size = box.biggest;
            _zoom = Zoom.none;
          }
          // 放大后也要清楚，又不能太占内存
          final wanted = _fitted.width * MediaQuery.devicePixelRatioOf(context) * 2.5;
          final most = _picture.ratio > 1 ? 4096 / _picture.ratio : 4096.0;
          return Stack(
            children: [
              Positioned.fill(
                child: ReaderGestures(
                  zoom: _zoom,
                  onZoom: (z, {required focus, required drift}) => setState(() => _zoom = z),
                  bounds: _bounds,
                  onPinching: (_) {},
                  onTap: (_) {},
                  instantTap: (_) => false,
                  justStopped: () => false,
                  vertical: false,
                  onEdge: (_) {},
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.translationValues(_zoom.pan.dx, _zoom.pan.dy, 0)
                      ..scaleByDouble(_zoom.scale, _zoom.scale, 1, 1),
                    child: Center(
                      child: SizedBox.fromSize(
                        size: _fitted,
                        child: Image(
                          key: ValueKey(_tries),
                          image: BookImageProvider(widget.book, widget.picture.path, max(1, min(wanted, most)).round()),
                          fit: BoxFit.fill,
                          semanticLabel: '图片',
                          frameBuilder: (_, child, frame, _) =>
                              frame == null ? const Delayed(child: Center(child: LoadingEyes())) : child,
                          errorBuilder: (_, _, _) => OverflowBox(
                            maxHeight: _size.height,
                            maxWidth: _size.width,
                            child: BrokenPage(failedAgain: _tries > 0, onReload: () => setState(() => _tries++)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: AppSpace.l,
                top: MediaQuery.viewPaddingOf(context).top + AppSpace.xs,
                child: RoundButton(
                  AppIcons.close,
                  label: '关闭',
                  color: MenuSkin.dark.surface,
                  onTap: () => Navigator.pop(context),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
