#ifndef CDISK_SCANNER_H
#define CDISK_SCANNER_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const char *path;
    int64_t size_bytes;
    int64_t file_count;
    int64_t error_count;
    bool is_directory;
} MDSRawEntry;

typedef void (*MDSEntryCallback)(const MDSRawEntry *entry, void *context);
typedef void (*MDSProgressCallback)(int64_t entries_visited, int64_t bytes_counted, const char *current_path, void *context);

/// Scans root_path (e.g. "/System/Volumes/Data") staying on one APFS device,
/// counting physical allocated blocks (st_blocks * 512) and deduplicating hard links.
/// Calls entry_cb for every entry with size_bytes >= min_size_bytes (and always for root).
/// Returns 0 on success, 1 on cancellation, negative errno on error.
int mds_scan_volume(
    const char *root_path,
    int64_t min_size_bytes,
    volatile int32_t *cancel_flag,
    MDSEntryCallback entry_cb,
    MDSProgressCallback progress_cb,
    void *context
);

#ifdef __cplusplus
}
#endif

#endif
