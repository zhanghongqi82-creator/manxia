# 解压 RAR 和 7Z 的代码

编译 App 和跑测试时，`hook/build.dart` 自动编译这里的代码，不用手动操作。

| 文件夹 | 内容 |
|---|---|
| `unpack.c` | 自己写的：把 RAR/7Z 转成只存放、不压缩的 ZIP |
| `libarchive/` | libarchive 3.8.12 的一部分，原样复制，没有改动 |
| `xz/` | xz 5.8.5 里 liblzma 的一部分（0BSD），原样复制，没有改动 |
| `config/` | 编译设置，由 cmake 在两端各生成一次后整理。只开了 zlib 和 liblzma |

- 来源：https://github.com/libarchive/libarchive/releases/tag/v3.8.12 ，sha256 `eee4c0cd98fd69ca77fa1d8aaca8fc5ecbb93551f3f577ab4fa81cee86faa950`
- 来源：https://github.com/tukaani-project/xz/releases/tag/v5.8.5 ，sha256 `753b33d20371fc0765e202763ef7771000b255fcb0b73951cf8c2baa86be47d2`
- 只放了链接时真正用到的 C 文件和它们的头文件。升级时用新版本的同名文件替换，编译报缺文件再补。
- 升级后要重跑 `test/unpack_test.dart`，并更新 `assets/licenses/`。
- 已知：libarchive 不核对 RAR 4 的内容，也不核对 RAR 5 里“只存放、没压缩”的内容。这样的图坏了也会转过去，看到那一页时才发现，和 ZIP 一样。
