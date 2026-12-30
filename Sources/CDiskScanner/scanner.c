#include "CDiskScanner.h"

#include <errno.h>
#include <fts.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

// Open-addressed hash set for hard-linked inode deduplication.
typedef struct {
    uint64_t *keys;
    size_t capacity;
    size_t count;
} InodeSet;

static bool inode_set_init(InodeSet *set, size_t initial_cap) {
    set->capacity = initial_cap;
    set->count = 0;
    set->keys = (uint64_t *)calloc(initial_cap, sizeof(uint64_t));
    return set->keys != NULL;
}

static void inode_set_free(InodeSet *set) {
    free(set->keys);
    set->keys = NULL;
    set->capacity = 0;
    set->count = 0;
}

static inline uint64_t hash_u64(uint64_t x) {
    x ^= x >> 33;
    x *= 0xff51afd7ed558ccdULL;
    x ^= x >> 33;
    x *= 0xc4ceb9fe1a85ec53ULL;
    x ^= x >> 33;
    return x;
}

static bool inode_set_grow(InodeSet *set) {
    size_t new_cap = set->capacity * 2;
    uint64_t *new_keys = (uint64_t *)calloc(new_cap, sizeof(uint64_t));
    if (!new_keys) return false;
    size_t mask = new_cap - 1;
    for (size_t i = 0; i < set->capacity; i++) {
        uint64_t k = set->keys[i];
        if (k != 0) {
            size_t idx = (size_t)hash_u64(k) & mask;
            while (new_keys[idx] != 0) idx = (idx + 1) & mask;
            new_keys[idx] = k;
        }
    }
    free(set->keys);
    set->keys = new_keys;
    set->capacity = new_cap;
    return true;
}

// Returns true if inserted (first time seen), false if already present.
static bool inode_set_insert(InodeSet *set, uint64_t ino) {
    uint64_t key = ino == 0 ? UINT64_MAX : ino;
    if ((set->count + 1) * 10 >= set->capacity * 7) {
        if (!inode_set_grow(set)) return true;
    }
    size_t mask = set->capacity - 1;
    size_t idx = (size_t)hash_u64(key) & mask;
    while (set->keys[idx] != 0) {
        if (set->keys[idx] == key) return false;
        idx = (idx + 1) & mask;
    }
    set->keys[idx] = key;
    set->count++;
    return true;
}

typedef struct {
    int64_t size;
    int64_t files;
    int64_t errors;
} DirAccum;

int mds_scan_volume(
    const char *root_path,
    int64_t min_size_bytes,
    volatile int32_t *cancel_flag,
    MDSEntryCallback entry_cb,
    MDSProgressCallback progress_cb,
    void *context
) {
    if (!root_path || !entry_cb) return -EINVAL;

    char *root_dup = strdup(root_path);
    if (!root_dup) return -ENOMEM;

    size_t root_len = strlen(root_dup);
    while (root_len > 1 && root_dup[root_len - 1] == '/') {
        root_dup[--root_len] = '\0';
    }
    bool strip_root_prefix = (strcmp(root_dup, "/") != 0);

    char *paths[2] = { root_dup, NULL };
    FTS *tree = fts_open(paths, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, NULL);
    if (!tree) {
        int err = errno;
        free(root_dup);
        return -(err ? err : EIO);
    }

    InodeSet links;
    if (!inode_set_init(&links, 65536)) {
        fts_close(tree);
        free(root_dup);
        return -ENOMEM;
    }

    size_t dirs_cap = 256;
    DirAccum *dirs = (DirAccum *)calloc(dirs_cap, sizeof(DirAccum));
    if (!dirs) {
        inode_set_free(&links);
        fts_close(tree);
        free(root_dup);
        return -ENOMEM;
    }

    dev_t root_dev = 0;
    int64_t visited = 0;
    int64_t total_bytes = 0;
    int result = 0;

    while (true) {
        if (cancel_flag && *cancel_flag != 0) {
            result = 1;
            break;
        }

        errno = 0;
        FTSENT *e = fts_read(tree);
        if (!e) {
            if (errno != 0) result = -errno;
            break;
        }

        int d = (int)e->fts_level;
        if (d < 0) continue;

        if ((size_t)(d + 2) > dirs_cap) {
            size_t next_cap = dirs_cap * 2;
            while (next_cap < (size_t)(d + 2)) next_cap *= 2;
            DirAccum *grown = (DirAccum *)realloc(dirs, next_cap * sizeof(DirAccum));
            if (!grown) {
                result = -ENOMEM;
                break;
            }
            memset(grown + dirs_cap, 0, (next_cap - dirs_cap) * sizeof(DirAccum));
            dirs = grown;
            dirs_cap = next_cap;
        }

        DirAccum *parent = &dirs[d];
        DirAccum *cur = &dirs[d + 1];
        struct stat *st = e->fts_statp;
        const char *rel = strip_root_prefix ? (e->fts_path + root_len) : e->fts_path;

        if (e->fts_info == FTS_D) {
            cur->size = 0;
            cur->files = 0;
            cur->errors = 0;
            if (d == 0 && st) root_dev = st->st_dev;
            if ((st && st->st_dev != root_dev) ||
                strcmp(rel, "/Volumes") == 0 ||
                strcmp(rel, "/home") == 0 ||
                strcmp(rel, "/dev") == 0) {
                fts_set(tree, e, FTS_SKIP);
            }
            continue;
        }

        if (e->fts_info == FTS_DNR || e->fts_info == FTS_ERR ||
            e->fts_info == FTS_NS || e->fts_info == FTS_DC) {
            parent->errors++;
            continue;
        }

        if (!st || st->st_dev != root_dev) continue;

        bool is_dir = (e->fts_info == FTS_DP);
        if (!is_dir && st->st_nlink > 1) {
            if (!inode_set_insert(&links, (uint64_t)st->st_ino)) {
                continue;
            }
        }

        DirAccum acc;
        if (is_dir) {
            acc = *cur;
            acc.size += (int64_t)st->st_blocks * 512LL;
        } else {
            acc.size = (int64_t)st->st_blocks * 512LL;
            acc.files = 1;
            acc.errors = 0;
            total_bytes += acc.size;
        }

        parent->size += acc.size;
        parent->files += acc.files;
        parent->errors += acc.errors;

        if (acc.size >= min_size_bytes || d == 0) {
            MDSRawEntry raw;
            raw.path = rel;
            raw.size_bytes = acc.size;
            raw.file_count = acc.files;
            raw.error_count = acc.errors;
            raw.is_directory = is_dir;
            entry_cb(&raw, context);
        }

        visited++;
        if (progress_cb && ((visited & 0xFFFF) == 0 || (is_dir && d <= 1))) {
            progress_cb(visited, total_bytes, (d <= 2 && rel[0] != '\0') ? rel : root_dup, context);
        }
    }

    free(dirs);
    inode_set_free(&links);
    fts_close(tree);
    free(root_dup);
    return result;
}
