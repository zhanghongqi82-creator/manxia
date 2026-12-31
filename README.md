<img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-Light.png" width="96" alt="啃书怪图标">

# 啃书怪

用手机里保存的压缩包看漫画，也能看小说。用 Flutter 开发，支持 Android 和 iOS。

不联网，不申请权限，没有账号和广告。**不提供、不搜索、不内置任何漫画或小说。**

## 功能

截图来自 iPhone 模拟器。里面的漫画是为这份说明画的示例，小说是《西游记》。App 里不带任何书。

### 书架和导入

<table>
<tr>
<td width="33%"><img src="docs/images/shelf.webp" alt="书架，六本书，封面下面有进度条"></td>
<td width="33%"><img src="docs/images/converting.webp" alt="正在转换 7Z，进度 62%，另一本在排队"></td>
<td width="33%"><img src="docs/images/import-result.webp" alt="导入结果，列出三个没有导入的文件和原因"></td>
</tr>
<tr>
<td valign="top"><b>书架</b><br>漫画和小说放在一起，最近看的在最前面，封面下面能看到进度。长按一本可以改名、换封面或移除；书多了会出现搜索和排序。</td>
<td valign="top"><b>导入</b><br>可以一次选多个文件。RAR 和 7Z 会先转成 App 自己的格式，比 ZIP 慢一些，转完后翻页一样快。点 × 能取消，等的时候可以先看别的书。</td>
<td valign="top"><b>导入结果</b><br>没导入成功的会逐个写明原因，比如有密码、分卷、文件损坏。</td>
</tr>
</table>

- 漫画：ZIP/CBZ、RAR/CBR、7Z/CB7
- 小说：TXT、EPUB
- 一个压缩包就是一部，按文件夹自动分章节；每一话单独打包、再装进一个大包的也能看

### 看漫画

<table>
<tr>
<td width="33%"><img src="docs/images/scroll.webp" alt="上下滚动看长条漫画，两章接在一起"></td>
<td width="33%"><img src="docs/images/paged.webp" alt="左右翻页看分格漫画，下面是进度条和菜单"></td>
<td width="33%"><img src="docs/images/chapters.webp" alt="目录面板，第 3 话标着正在看"></td>
</tr>
<tr>
<td valign="top"><b>上下滚动</b><br>适合长条漫画，看完一章自动接上下一章。</td>
<td valign="top"><b>左右翻页</b><br>适合一页一页的漫画。第一次打开时按图片长短自动选阅读方式，也能随时切换。双指或双击可以放大，Android 上还能用音量键翻页。</td>
<td valign="top"><b>目录和书签</b><br>随时跳到别的章节，可以倒序；看到哪一页会自动记住。</td>
</tr>
</table>

### 看小说

<table>
<tr>
<td width="33%"><img src="docs/images/novel.webp" alt="米黄色背景的小说页面，下面是文字设置面板"></td>
<td valign="top"><b>文字设置</b><br>字号、行距、四种背景，左右翻页或上下滚动。<br><br><b>TXT</b><br>自动识别常见的中文编码和章节；认错了可以自己选编码。<br><br><b>EPUB</b><br>按书里的目录分章，能看插图，点插图可以全屏放大。</td>
</tr>
</table>

### 备份

在“设置 → 备份书架”把书名、进度、书签和自己换的封面存成一个文件，换手机后再恢复。备份里**不含**漫画和小说文件，恢复后要重新导入。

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

啃书怪自己的代码用 [MIT 许可](LICENSE)。

`native/` 里带了第三方代码，各自按原来的许可：

- [libarchive](https://github.com/libarchive/libarchive) 3.8.12 的一部分：BSD 类许可，见 [COPYING](native/libarchive/COPYING)
- [XZ Utils](https://github.com/tukaani-project/xz) 5.8.5 里 liblzma 的一部分：0BSD，见 [assets/licenses/liblzma.txt](assets/licenses/liblzma.txt)

其他依赖的许可在 App 的“设置 → 开源许可”里能看到。
