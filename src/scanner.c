#include "scanner.h"
#include <sys/attr.h>
#include <sys/vnode.h>
#include <sys/stat.h>
#include <sys/resource.h>
#include <sys/param.h>
#include <fcntl.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <zlib.h>

#define BUF_SIZE (32 * 1024)

typedef struct { uint64_t *slots; size_t cap, count; } inode_set;

typedef struct {
    char path[MAXPATHLEN];
    dev_t dev;
    uint64_t min_dir, min_file;
    cs_progress *progress;
    cs_callback cb;
    void *ctx;
    inode_set seen;          // uniquement les fichiers à plusieurs liens physiques
} walker;

static bool set_insert(inode_set *s, uint64_t v) {   // true si nouveau
    if (v == 0) return true;
    if ((s->count + 1) * 2 > s->cap) {
        size_t ncap = s->cap ? s->cap * 2 : 1024;
        uint64_t *n = calloc(ncap, sizeof *n);
        if (!n) return true;
        for (size_t i = 0; i < s->cap; i++) if (s->slots[i]) {
            size_t h = (s->slots[i] * 0x9E3779B97F4A7C15ull) & (ncap - 1);
            while (n[h]) h = (h + 1) & (ncap - 1);
            n[h] = s->slots[i];
        }
        free(s->slots); s->slots = n; s->cap = ncap;
    }
    size_t h = (v * 0x9E3779B97F4A7C15ull) & (s->cap - 1);
    while (s->slots[h]) { if (s->slots[h] == v) return false; h = (h + 1) & (s->cap - 1); }
    s->slots[h] = v; s->count++;
    return true;
}

static uint64_t walk(walker *w, int fd, size_t len) {
    struct attrlist al = { .bitmapcount = ATTR_BIT_MAP_COUNT };
    al.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_ERROR | ATTR_CMN_NAME |
                    ATTR_CMN_OBJTYPE | ATTR_CMN_FLAGS | ATTR_CMN_FILEID;
    al.fileattr = ATTR_FILE_LINKCOUNT | ATTR_FILE_ALLOCSIZE;

    char *buf = malloc(BUF_SIZE);
    if (!buf) return 0;
    uint64_t total = 0;

    for (;;) {
        if (w->progress->cancel) break;
        int n = getattrlistbulk(fd, &al, buf, BUF_SIZE, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        char *entry = buf;
        for (int i = 0; i < n && !w->progress->cancel; i++) {
            uint32_t elen; memcpy(&elen, entry, 4);
            char *p = entry + 4;
            entry += elen;
            attribute_set_t got; memcpy(&got, p, sizeof got); p += sizeof got;
            if (got.commonattr & ATTR_CMN_ERROR) {
                uint32_t e; memcpy(&e, p, 4); p += 4;
                if (e) continue;
            }
            if (!(got.commonattr & ATTR_CMN_NAME)) continue;
            attrreference_t ref; memcpy(&ref, p, sizeof ref);
            const char *name = p + ref.attr_dataoffset; p += sizeof ref;
            fsobj_type_t type = VNON; uint32_t flags = 0; uint64_t ino = 0;
            if (got.commonattr & ATTR_CMN_OBJTYPE) { memcpy(&type, p, sizeof type); p += sizeof type; }
            if (got.commonattr & ATTR_CMN_FLAGS)   { memcpy(&flags, p, 4); p += 4; }
            if (got.commonattr & ATTR_CMN_FILEID)  { memcpy(&ino, p, 8); p += 8; }

            size_t nlen = strlen(name);
            if (len + nlen + 2 > sizeof w->path) continue;
            w->path[len] = '/';
            memcpy(w->path + len + 1, name, nlen + 1);
            size_t clen = len + 1 + nlen;

            if (type == VDIR) {
                if (flags & SF_DATALESS) { w->path[len] = 0; continue; }
                int cfd = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
                if (cfd < 0) {
                    if (errno == EPERM || errno == EACCES) w->cb(w->ctx, CS_DENIED, w->path, 0);
                } else {
                    struct stat st;
                    if (fstat(cfd, &st) == 0 && st.st_dev == w->dev) total += walk(w, cfd, clen);
                    close(cfd);
                }
            } else {
                uint32_t links = 1; int64_t size = 0;
                if (got.fileattr & ATTR_FILE_LINKCOUNT) { memcpy(&links, p, 4); p += 4; }
                if (got.fileattr & ATTR_FILE_ALLOCSIZE) { memcpy(&size, p, 8); p += 8; }
                w->progress->files++;
                if (size > 0 && (links < 2 || set_insert(&w->seen, ino))) {
                    total += (uint64_t)size;
                    w->progress->bytes += (uint64_t)size;
                    if ((uint64_t)size >= w->min_file) w->cb(w->ctx, CS_FILE, w->path, (uint64_t)size);
                }
            }
            w->path[len] = 0;
        }
    }
    free(buf);
    if (total >= w->min_dir && !w->progress->cancel) w->cb(w->ctx, CS_DIR, w->path, total);
    return total;
}

uint64_t cs_scan(const char *root, uint64_t min_dir, uint64_t min_file,
                 cs_progress *progress, cs_callback cb, void *ctx) {
    setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                   IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
    int fd = open(root, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) return 0;
    struct stat st;
    walker *w = calloc(1, sizeof *w);
    if (!w || fstat(fd, &st) != 0) { free(w); close(fd); return 0; }
    strlcpy(w->path, root, sizeof w->path);
    w->dev = st.st_dev; w->min_dir = min_dir; w->min_file = min_file;
    w->progress = progress; w->cb = cb; w->ctx = ctx;
    uint64_t total = walk(w, fd, strlen(w->path));
    close(fd); free(w->seen.slots); free(w);
    return total;
}

uint64_t cs_volume_used(const char *path) {
    struct attrlist al = { .bitmapcount = ATTR_BIT_MAP_COUNT };
    al.volattr = ATTR_VOL_INFO | ATTR_VOL_SPACEUSED;
    struct { uint32_t len; off_t used; } __attribute__((packed, aligned(4))) r = {0};
    if (getattrlist(path, &al, &r, sizeof r, 0) != 0) return 0;
    return r.used > 0 ? (uint64_t)r.used : 0;
}

uint32_t cs_crc32(const char *path, bool *ok, const cs_progress *progress) {
    *ok = false;
    int fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return 0;
    enum { SIZE = 256 * 1024 };
    unsigned char *buf = malloc(SIZE);
    uLong crc = crc32(0L, Z_NULL, 0);
    ssize_t n = -1;
    while (buf && !progress->cancel && (n = read(fd, buf, SIZE)) > 0) crc = crc32(crc, buf, (uInt)n);
    *ok = n == 0;
    free(buf); close(fd);
    return (uint32_t)crc;
}
