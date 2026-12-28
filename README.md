<img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-Light.png" width="96" alt="漫匣图标">

# 漫匣

用手机里保存的压缩包看漫画，也能看小说。用 Flutter 开发，支持 Android 和 iOS。

不联网，不申请权限，没有账号和广告。**不提供、不搜索、不内置任何漫画或小说。**

## 功能

- 漫画：ZIP/CBZ、RAR/CBR、7Z/CB7；小说：TXT、EPUB
- 一个压缩包就是一部，按文件夹自动分章节；每一话单独打包、再装进一个大包的也能看
- 上下滚动和左右翻页，自动判断，也能自己切换
- 书架：搜索、排序、筛选、改名、换封面
- 目录、书签、阅读进度；书架可以备份和恢复（备份里不含漫画文件）
- 小说自动识别常见中文编码和章节

RAR 和 7Z 在导入时转成 App 自己的格式，比 ZIP 慢一些，转完后翻页一样快。

## 不支持

- 有密码的压缩包、分卷压缩包、有版权保护的 EPUB
- 少见的 7Z 压缩方式（BZip2、Zstd）

## 编译

需要 Flutter 3.47.7（Dart 3.13.5 以上）。编译 Android 要装 NDK，编译 iOS 要装 Xcode（iOS 15 以上）。

```bash
flutter pub get
```

```bash
flutter test
```

```bash
flutter build apk --release --target-platform android-arm64
```

解压 RAR 和 7Z 的 C 代码会在编译时自动编好，不用手动操作，见 [native/README.md](native/README.md)。

- Android 正式包目前用调试签名。要发给别人用，请先在 `android/app/build.gradle.kts` 换成自己的签名。
- 编译时设环境变量 `COMIC_TEST=1`，Android 会装成单独的一份，不影响已经装好的正式版。

## 目前的情况

- 作者自己在 Android 手机上日常使用；iPhone 只在模拟器上测过。
- 界面只有简体中文。
- 代码注释里的 `DD-xxx` 是开发时的设计决定编号，对应的文档没有公开。

## 代码在哪里

| 文件夹 | 内容 |
|---|---|
| `lib/comic/` | 读压缩包、分章节、解码图片 |
| `lib/novel/` | 读 TXT 和 EPUB、排版 |
| `lib/data/` | 书架、导入、备份 |
| `lib/pages/`、`lib/ui/` | 界面 |
| `native/` | 解压 RAR 和 7Z 的 C 代码 |

## 许可

漫匣自己的代码用 [MIT 许可](LICENSE)。

`native/` 里带了第三方代码，各自按原来的许可：

- [libarchive](https://github.com/libarchive/libarchive) 3.8.12 的一部分：BSD 类许可，见 [COPYING](native/libarchive/COPYING)
- [XZ Utils](https://github.com/tukaani-project/xz) 5.8.5 里 liblzma 的一部分：0BSD，见 [assets/licenses/liblzma.txt](assets/licenses/liblzma.txt)

其他依赖的许可在 App 的“设置 → 开源许可”里能看到。
