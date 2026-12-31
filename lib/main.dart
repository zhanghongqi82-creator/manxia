import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/library.dart';
import 'frames.dart';
import 'pages/shelf_page.dart';
import 'ui/controls.dart';
import 'ui/glass.dart';
import 'ui/tokens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]); // DD-017
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Material Symbols',
    ], await rootBundle.loadString('assets/licenses/apache-2.0.txt'));
    yield LicenseEntryWithLineBreaks(const ['libarchive'], await rootBundle.loadString('assets/licenses/libarchive.txt'));
    yield LicenseEntryWithLineBreaks(const ['liblzma'], await rootBundle.loadString('assets/licenses/liblzma.txt'));
  });
  await initGlass();
  if (const bool.fromEnvironment('FRAMES')) logFrames();
  await _start();
}

Future<void> _start() async {
  final Library library;
  try {
    library = await Library.open();
  } on Exception {
    return runApp(const ComicApp(home: StartFailedPage(onRetry: _start)));
  }
  runApp(ProviderScope(overrides: [libraryProvider.overrideWithValue(library)], child: const ComicApp()));
}

/// 书架数据读不出来，比如手机空间全满。设计稿没有这个画面，按空书架的样子排。
class StartFailedPage extends StatelessWidget {
  const StartFailedPage({required this.onRetry, super.key});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('书架打不开', style: AppText.title),
          const SizedBox(height: AppSpace.s),
          Text('请检查手机空间后重试', style: AppText.small.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: AppSpace.xxl),
          PillButton('重试', width: 200, onTap: onRetry),
        ],
      ),
    ),
  );
}

class ComicApp extends StatelessWidget {
  const ComicApp({this.home = const ShelfPage(), super.key});
  final Widget home;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
    child: MaterialApp(
      title: '漫匣',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      // 界面只有深色；不固定的话，手机用浅色模式时玻璃会先亮一下再变暗
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(platformBrightness: Brightness.dark),
        // iPhone 最大能放到 3 倍多，那时一行放不下几个字；和安卓一样最多 2 倍
        child: MediaQuery.withClampedTextScaling(maxScaleFactor: 2, child: child!),
      ),
      home: home,
    ),
  );
}
