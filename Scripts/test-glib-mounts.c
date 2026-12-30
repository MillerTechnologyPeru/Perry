// Link an x86_64 macOS client against gio-2.0 and glib-2.0 (>= 2.84).
// In a private mount namespace, supply this /etc/fstab:
// /dev/disk8s1 /Volumes/Archive hfs ro,noauto,user 1 2
// /dev/disk9s1 /Volumes/Work apfs rw,noauto,user 0 1
// Set PERRY_DISCS=Archive=/absolute/path/to/an/empty/directory.
// Only Archive is live. No device is mounted or opened.
typedef struct GList {
    void *data;
    struct GList *next, *prev;
} GList;
typedef struct GUnixMountPoint GUnixMountPoint;
typedef struct GUnixMountEntry GUnixMountEntry;
extern GList *g_unix_mount_points_get(unsigned long long *);
extern GList *g_unix_mount_entries_get(unsigned long long *);
extern const char *g_unix_mount_point_get_mount_path(GUnixMountPoint *);
extern const char *g_unix_mount_point_get_device_path(GUnixMountPoint *);
extern const char *g_unix_mount_point_get_fs_type(GUnixMountPoint *);
extern const char *g_unix_mount_point_get_options(GUnixMountPoint *);
extern const char *g_unix_mount_entry_get_mount_path(GUnixMountEntry *);
extern void g_unix_mount_point_free(GUnixMountPoint *);
extern void g_unix_mount_entry_free(GUnixMountEntry *);
extern void g_list_free(GList *);
extern int strcmp(const char *, const char *);
extern int printf(const char *, ...);

int main(void) {
    GList *points = g_unix_mount_points_get(0);
    int archive = 0, work = 0;
    for (GList *item = points; item; item = item->next) {
        GUnixMountPoint *point = item->data;
        const char *path = g_unix_mount_point_get_mount_path(point);
        const char *device = g_unix_mount_point_get_device_path(point);
        const char *type = g_unix_mount_point_get_fs_type(point);
        const char *options = g_unix_mount_point_get_options(point);
        printf("Configured: %s %s %s %s\n", device, path, type, options);
        if (!strcmp(path, "/Volumes/Archive") && !strcmp(device, "/dev/disk8s1") &&
            !strcmp(type, "hfs") && !strcmp(options, "ro,noauto,user")) archive++;
        else if (!strcmp(path, "/Volumes/Work") && !strcmp(device, "/dev/disk9s1") &&
                 !strcmp(type, "apfs") && !strcmp(options, "rw,noauto,user")) work++;
        else return 1;
        g_unix_mount_point_free(point);
    }
    g_list_free(points);
    if (archive != 1 || work != 1) return 2;

    GList *entries = g_unix_mount_entries_get(0);
    int live = 0;
    for (GList *item = entries; item; item = item->next) {
        const char *path = g_unix_mount_entry_get_mount_path(item->data);
        if (!strcmp(path, "/Volumes/Work")) return 3;
        if (!strcmp(path, "/Volumes/Archive")) live++;
        g_unix_mount_entry_free(item->data);
    }
    g_list_free(entries);
    if (live != 1) return 4;
    printf("PASS Archive is live and Work is configured only\n");
    return 0;
}
