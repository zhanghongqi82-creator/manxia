// 把 RAR 或 7Z 转成只存放、不压缩的 ZIP，边解边写，不在手机上留中间文件。
// 只取图片和里面的 ZIP，和 comic_file.dart 认的格式一致。
#include <archive.h>
#include <archive_entry.h>
#include <errno.h>
#include <fcntl.h>
#include <locale.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/statvfs.h>
#include <unistd.h>
#include <zlib.h>
#ifdef __APPLE__
#include <xlocale.h>
#endif

// 顺序和 unpack.dart 里的 UnpackResult 一致
enum { OK, DAMAGED, ENCRYPTED, UNSUPPORTED, NO_IMAGES, NO_SPACE, READ_FAILED, WRITE_FAILED, CANCELLED };

// 结构和 unpack.dart 里的 UnpackState 一致
typedef struct {
  volatile int64_t read;      // 已经读了多少原文件
  volatile int32_t cancelled; // 界面写入 1 就停
  int32_t files;
  char detail[256];
} State;

#define SPARE_BYTES (200ull << 20) // 和复制时一样，给手机留的空间
#define SPACE_STEP (32ull << 20)
#define BLOCK (256 << 10)

typedef struct {
  FILE *f;
  const char *path;
  uint64_t at, checked;
  uint8_t *dir; // ZIP 末尾的目录
  size_t dir_len, dir_cap;
  uint64_t count;
} Zip;

static void p16(uint8_t *p, uint32_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
static void p32(uint8_t *p, uint32_t v) { p16(p, v); p16(p + 2, v >> 16); }
static void p64(uint8_t *p, uint64_t v) { p32(p, (uint32_t)v); p32(p + 4, (uint32_t)(v >> 32)); }

static int write_failed(void) { return errno == ENOSPC || errno == EDQUOT ? NO_SPACE : WRITE_FAILED; }

static int has_space(const char *path) {
  struct statvfs s;
  return statvfs(path, &s) != 0 || (uint64_t)s.f_bavail * s.f_frsize >= SPARE_BYTES;
}

static int put(Zip *z, const void *p, size_t n) {
  if (n && fwrite(p, 1, n, z->f) != n) return write_failed();
  z->at += n;
  if (z->at - z->checked >= SPACE_STEP) {
    z->checked = z->at;
    if (!has_space(z->path)) return NO_SPACE;
  }
  return OK;
}

static int put_dir(Zip *z, const void *p, size_t n) {
  if (z->dir_len + n > z->dir_cap) {
    size_t cap = (z->dir_len + n) * 2 + 4096;
    uint8_t *q = realloc(z->dir, cap);
    if (!q) return WRITE_FAILED;
    z->dir = q;
    z->dir_cap = cap;
  }
  memcpy(z->dir + z->dir_len, p, n);
  z->dir_len += n;
  return OK;
}

static int finish_zip(Zip *z) {
  uint64_t start = z->at, len = z->dir_len;
  int r = put(z, z->dir, z->dir_len);
  uint8_t e[56 + 20 + 22] = {0};
  size_t skip = 76;
  if (z->count >= 0xffff || start >= 0xffffffff || len >= 0xffffffff) {
    skip = 0;
    p32(e, 0x06064b50); p64(e + 4, 44); p16(e + 12, 45); p16(e + 14, 45);
    p64(e + 24, z->count); p64(e + 32, z->count); p64(e + 40, len); p64(e + 48, start);
    p32(e + 56, 0x07064b50); p64(e + 64, start + len); p32(e + 72, 1);
  }
  uint8_t *t = e + 76;
  uint32_t count = z->count >= 0xffff ? 0xffff : (uint32_t)z->count;
  p32(t, 0x06054b50); p16(t + 8, count); p16(t + 10, count);
  p32(t + 12, len >= 0xffffffff ? 0xffffffff : (uint32_t)len);
  p32(t + 16, start >= 0xffffffff ? 0xffffffff : (uint32_t)start);
  if (!r) r = put(z, e + skip, sizeof e - skip);
  if (!r && (fflush(z->f) || fsync(fileno(z->f)))) r = write_failed();
  return r;
}

static int ends_with(const char *name, const char *const *list) {
  const char *dot = strrchr(name, '.');
  if (!dot) return 0;
  for (; *list; list++)
    if (!strcasecmp(dot + 1, *list)) return 1;
  return 0;
}
static const char *const WANTED[] = {"jpg", "jpeg", "png", "webp", "gif", "zip", "cbz", NULL};
static const char *const NESTED[] = {"rar", "cbr", "7z", "cb7", NULL};

static int is_utf8(const char *s) {
  const uint8_t *p = (const uint8_t *)s;
  while (*p) {
    int n = *p < 0x80 ? 0 : *p >> 5 == 6 ? 1 : *p >> 4 == 14 ? 2 : *p >> 3 == 30 ? 3 : -1;
    if (n < 0) return 0;
    for (p++; n > 0; n--, p++)
      if (*p >> 6 != 2) return 0;
  }
  return 1;
}

// libarchive 只给文字说明，从里面分出原因
static int problem_of(struct archive *a, State *s, int fallback) {
  const char *m = archive_error_string(a);
  snprintf(s->detail, sizeof s->detail, "%s", m ? m : "");
  if (strcasestr(s->detail, "encrypt") || strcasestr(s->detail, "password")) return ENCRYPTED;
  if (strcasestr(s->detail, "unsupported") || strcasestr(s->detail, "not supported")) return UNSUPPORTED;
  if (archive_errno(a) == EIO) return READ_FAILED;
  return fallback;
}

static int copy_entry(struct archive *a, struct archive_entry *e, const char *name, Zip *z, State *s) {
  size_t len = strlen(name);
  if (len > 0xffff) return DAMAGED;
  uint8_t h[46 + 12] = {0};
  uint32_t flags = is_utf8(name) ? 0x800 : 0; // 不是 UTF-8 的，打开时再判断编码
  uint64_t start = z->at, size = 0;
  p32(h, 0x04034b50); p16(h + 4, 20); p16(h + 6, flags); p16(h + 26, (uint32_t)len);
  int r = put(z, h, 30);
  if (!r) r = put(z, name, len);
  uint32_t crc = 0;
  while (!r) {
    const void *b;
    size_t n;
    la_int64_t off;
    int got = archive_read_data_block(a, &b, &n, &off);
    s->read = archive_filter_bytes(a, -1);
    if (s->cancelled) return CANCELLED;
    if (got == ARCHIVE_EOF) break;
    if (got != ARCHIVE_OK) return problem_of(a, s, DAMAGED);
    if (!n) continue; // 结尾可能有空的一块，带着的位置和指针不能用
    if ((uint64_t)off != size) return DAMAGED;
    crc = (uint32_t)crc32(crc, b, (uInt)n);
    size += n;
    r = put(z, b, n);
  }
  if (r) return r;
  if (archive_entry_size_is_set(e) && (uint64_t)archive_entry_size(e) != size) return DAMAGED;
  if (size >= 0xffffffff) return UNSUPPORTED; // 单个文件，不是整包

  uint8_t v[12];
  p32(v, crc); p32(v + 4, (uint32_t)size); p32(v + 8, (uint32_t)size);
  if (fseeko(z->f, (off_t)start + 14, SEEK_SET) || fwrite(v, 1, 12, z->f) != 12 || fseeko(z->f, 0, SEEK_END))
    return write_failed();

  int big = start >= 0xffffffff;
  memset(h, 0, sizeof h);
  p32(h, 0x02014b50); p16(h + 4, 45); p16(h + 6, big ? 45 : 20); p16(h + 8, flags);
  memcpy(h + 16, v, 12);
  p16(h + 28, (uint32_t)len); p16(h + 30, big ? 12 : 0);
  p32(h + 42, big ? 0xffffffff : (uint32_t)start);
  p16(h + 46, 1); p16(h + 48, 8); p64(h + 50, start);
  if ((r = put_dir(z, h, 46)) || (r = put_dir(z, name, len)) || (big && (r = put_dir(z, h + 46, 12)))) return r;
  z->count++;
  s->files++;
  return OK;
}

static int convert(struct archive *a, Zip *z, State *s) {
  int nested = 0;
  for (;;) {
    struct archive_entry *e;
    int r = archive_read_next_header(a, &e);
    s->read = archive_filter_bytes(a, -1);
    if (s->cancelled) return CANCELLED;
    if (r == ARCHIVE_EOF) break;
    if (archive_read_has_encrypted_entries(a) > 0) return ENCRYPTED;
    if (r < ARCHIVE_WARN) return problem_of(a, s, DAMAGED);
    if (archive_entry_is_encrypted(e)) return ENCRYPTED;
    if (archive_entry_filetype(e) == AE_IFDIR || archive_entry_filetype(e) == AE_IFLNK) continue;
    const char *name = archive_entry_pathname_utf8(e);
    if (!name) name = archive_entry_pathname(e);
    if (!name) { // 不能悄悄跳过，否则会漏页
      snprintf(s->detail, sizeof s->detail, "有文件读不出名字");
      return DAMAGED;
    }
    if (!ends_with(name, WANTED)) {
      nested |= ends_with(name, NESTED);
      continue;
    }
    // 读内容时会改动条目，名字先留一份
    char *copy = strdup(name);
    if (!copy) return DAMAGED;
    r = copy_entry(a, e, copy, z, s);
    free(copy);
    if (r) return r;
  }
  if (!z->count) return nested ? UNSUPPORTED : NO_IMAGES;
  return finish_zip(z);
}

// 从 fd 读；fd 小于 0 时打开 path。失败或取消时不留下 target。
__attribute__((visibility("default"))) int32_t mx_unpack(int32_t fd, const char *path, const char *target, State *s) {
  int own = fd < 0 ? open(path, O_RDONLY | O_CLOEXEC) : -1;
  if (own >= 0) fd = own;
  if (fd < 0 || lseek(fd, 0, SEEK_SET) != 0) {
    if (own >= 0) close(own);
    return READ_FAILED;
  }
  // 文件名要按 UTF-8 转换；只影响当前线程
  locale_t utf8 = newlocale(LC_CTYPE_MASK, "C.UTF-8", (locale_t)0);
  if (!utf8) utf8 = newlocale(LC_CTYPE_MASK, "UTF-8", (locale_t)0);
  if (!utf8) utf8 = newlocale(LC_CTYPE_MASK, "en_US.UTF-8", (locale_t)0);
  locale_t before = utf8 ? uselocale(utf8) : (locale_t)0;

  Zip z = {.path = target};
  int r = DAMAGED;
  struct archive *a = archive_read_new();
  if (a) {
    archive_read_support_format_rar(a);
    archive_read_support_format_rar5(a);
    archive_read_support_format_7zip(a);
    if (archive_read_open_fd(a, fd, BLOCK) != ARCHIVE_OK) {
      r = problem_of(a, s, DAMAGED);
    } else if (!(z.f = fopen(target, "wb"))) {
      r = write_failed();
    } else {
      setvbuf(z.f, NULL, _IOFBF, BLOCK);
      r = has_space(target) ? convert(a, &z, s) : NO_SPACE;
      if (fclose(z.f) && !r) r = write_failed();
      if (r) unlink(target);
    }
    archive_read_free(a);
  }
  free(z.dir);
  if (utf8) {
    uselocale(before);
    freelocale(utf8);
  }
  if (own >= 0) close(own);
  return r;
}
