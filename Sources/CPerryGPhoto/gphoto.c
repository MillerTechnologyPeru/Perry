#include "CPerryGPhoto.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

// libgphoto2's structures, as its headers have them, which the program
// that opens libgphoto2 at run time doesn't include: the compiler lays them
// out for each architecture as libgphoto2 was compiled.

typedef struct {
    char model[128];
    int status;
    int port;
    int speed[64];
    int operations;
    int file_operations;
    int folder_operations;
    int usb_vendor, usb_product, usb_class, usb_subclass, usb_protocol;
    char library[1024];
    char id[1024];
    int device_type;
    int reserved2, reserved3, reserved4, reserved5, reserved6, reserved7, reserved8;
} Abilities;

typedef struct {
    unsigned fields;
    unsigned status;
    uint64_t size;
    char type[64];
    uint32_t width, height;
} PreviewInfo;

typedef struct {
    unsigned fields;
    unsigned status;
    uint64_t size;
    char type[64];
    uint32_t width, height;
    unsigned permissions;
    time_t mtime;
} FileInfoFile;

typedef struct {
    unsigned fields;
    unsigned status;
    uint64_t size;
    char type[64];
} AudioInfo;

typedef struct {
    PreviewInfo preview;
    FileInfoFile file;
    AudioInfo audio;
} FileInfo;

enum { FIELD_TYPE = 1 << 0, FIELD_SIZE = 1 << 2, FIELD_MTIME = 1 << 7 };
enum { OPERATION_CAPTURE_IMAGE = 1 << 0, FILE_OPERATION_DELETE = 1 << 1, FOLDER_OPERATION_PUT_FILE = 1 << 1 };
enum { PORT_DISK = 8, FILE_TYPE_NORMAL = 1, USB_CLASS_MASS_STORAGE = 8 };

typedef void ContextHandle, AbilitiesListHandle, PortInfoListHandle, PortInfoHandle, ListHandle, CameraHandle, FileHandle;

static struct {
    void *library;
    ContextHandle *context;
    AbilitiesListHandle *abilities;
    PortInfoListHandle *ports;

    ContextHandle *(*context_new)(void);
    int (*abilities_list_new)(AbilitiesListHandle **);
    int (*abilities_list_load)(AbilitiesListHandle *, ContextHandle *);
    int (*abilities_list_detect)(AbilitiesListHandle *, PortInfoListHandle *, ListHandle *, ContextHandle *);
    int (*abilities_list_lookup_model)(AbilitiesListHandle *, const char *);
    int (*abilities_list_get_abilities)(AbilitiesListHandle *, int, Abilities *);
    int (*port_info_list_new)(PortInfoListHandle **);
    int (*port_info_list_load)(PortInfoListHandle *);
    int (*port_info_list_lookup_path)(PortInfoListHandle *, const char *);
    int (*port_info_list_get_info)(PortInfoListHandle *, int, PortInfoHandle **);
    int (*list_new)(ListHandle **);
    int (*list_free)(ListHandle *);
    int (*list_count)(ListHandle *);
    int (*list_get_name)(ListHandle *, int, const char **);
    int (*list_get_value)(ListHandle *, int, const char **);
    int (*camera_new)(CameraHandle **);
    int (*camera_set_abilities)(CameraHandle *, Abilities);
    int (*camera_set_port_info)(CameraHandle *, PortInfoHandle *);
    int (*camera_init)(CameraHandle *, ContextHandle *);
    int (*camera_exit)(CameraHandle *, ContextHandle *);
    int (*camera_unref)(CameraHandle *);
    int (*camera_folder_list_folders)(CameraHandle *, const char *, ListHandle *, ContextHandle *);
    int (*camera_folder_list_files)(CameraHandle *, const char *, ListHandle *, ContextHandle *);
    int (*camera_file_get_info)(CameraHandle *, const char *, const char *, FileInfo *, ContextHandle *);
    int (*file_new_from_fd)(FileHandle **, int);
    int (*camera_file_get)(CameraHandle *, const char *, const char *, int, FileHandle *, ContextHandle *);
    int (*file_unref)(FileHandle *);
} gp;

#define BIND(field, symbol) \
    if (!(*(void **)&gp.field = dlsym(gp.library, symbol))) return 0

static int load_once(void) {
    gp.library = dlopen("libgphoto2.so.6", RTLD_NOW | RTLD_LOCAL);
    if (!gp.library) return 0;
    BIND(context_new, "gp_context_new");
    BIND(abilities_list_new, "gp_abilities_list_new");
    BIND(abilities_list_load, "gp_abilities_list_load");
    BIND(abilities_list_detect, "gp_abilities_list_detect");
    BIND(abilities_list_lookup_model, "gp_abilities_list_lookup_model");
    BIND(abilities_list_get_abilities, "gp_abilities_list_get_abilities");
    BIND(port_info_list_new, "gp_port_info_list_new");
    BIND(port_info_list_load, "gp_port_info_list_load");
    BIND(port_info_list_lookup_path, "gp_port_info_list_lookup_path");
    BIND(port_info_list_get_info, "gp_port_info_list_get_info");
    BIND(list_new, "gp_list_new");
    BIND(list_free, "gp_list_free");
    BIND(list_count, "gp_list_count");
    BIND(list_get_name, "gp_list_get_name");
    BIND(list_get_value, "gp_list_get_value");
    BIND(camera_new, "gp_camera_new");
    BIND(camera_set_abilities, "gp_camera_set_abilities");
    BIND(camera_set_port_info, "gp_camera_set_port_info");
    BIND(camera_init, "gp_camera_init");
    BIND(camera_exit, "gp_camera_exit");
    BIND(camera_unref, "gp_camera_unref");
    BIND(camera_folder_list_folders, "gp_camera_folder_list_folders");
    BIND(camera_folder_list_files, "gp_camera_folder_list_files");
    BIND(camera_file_get_info, "gp_camera_file_get_info");
    BIND(file_new_from_fd, "gp_file_new_from_fd");
    BIND(camera_file_get, "gp_camera_file_get");
    BIND(file_unref, "gp_file_unref");
    gp.context = gp.context_new();
    if (!gp.context) return 0;
    if (gp.abilities_list_new(&gp.abilities) < 0 || gp.abilities_list_load(gp.abilities, gp.context) < 0) return 0;
    if (gp.port_info_list_new(&gp.ports) < 0 || gp.port_info_list_load(gp.ports) < 0) return 0;
    return 1;
}

int perry_gp_load(void) {
    static int state; // 0 not tried, 1 loaded, -1 not there
    if (state == 0) state = load_once() ? 1 : -1;
    return state > 0;
}

static void copy(char *to, size_t size, const char *from) {
    strncpy(to, from ? from : "", size - 1);
    to[size - 1] = 0;
}

int perry_gp_detect(perry_gp_camera *cameras, int max) {
    if (!perry_gp_load()) return -1;
    ListHandle *list;
    if (gp.list_new(&list) < 0) return -1;
    int count = 0;
    if (gp.abilities_list_detect(gp.abilities, gp.ports, list, gp.context) >= 0) {
        int found = gp.list_count(list);
        for (int i = 0; i < found && count < max; i++) {
            const char *model = NULL, *port = NULL;
            if (gp.list_get_name(list, i, &model) < 0 || gp.list_get_value(list, i, &port) < 0 || !model || !port) continue;
            perry_gp_camera *camera = &cameras[count];
            memset(camera, 0, sizeof *camera);
            copy(camera->model, sizeof camera->model, model);
            copy(camera->port, sizeof camera->port, port);
            Abilities abilities;
            int index = gp.abilities_list_lookup_model(gp.abilities, model);
            if (index >= 0 && gp.abilities_list_get_abilities(gp.abilities, index, &abilities) >= 0) {
                camera->usb_vendor = abilities.usb_vendor;
                camera->usb_product = abilities.usb_product;
                camera->usb_class = abilities.usb_class;
                camera->can_capture = abilities.operations & OPERATION_CAPTURE_IMAGE ? 1 : 0;
                camera->can_delete = abilities.file_operations & FILE_OPERATION_DELETE ? 1 : 0;
                camera->can_upload = abilities.folder_operations & FOLDER_OPERATION_PUT_FILE ? 1 : 0;
                camera->is_ptp = strstr(abilities.id, "ptp2") != NULL;
                camera->is_storage = abilities.usb_class == USB_CLASS_MASS_STORAGE || abilities.port == PORT_DISK;
            }
            count++;
        }
    }
    gp.list_free(list);
    return count;
}

void *perry_gp_open(const char *model, const char *port, int *error) {
    int status = -1;
    CameraHandle *camera = NULL;
    if (!perry_gp_load()) goto fail;
    int index = gp.abilities_list_lookup_model(gp.abilities, model);
    if (index < 0) { status = index; goto fail; }
    Abilities abilities;
    if ((status = gp.abilities_list_get_abilities(gp.abilities, index, &abilities)) < 0) goto fail;
    int path = gp.port_info_list_lookup_path(gp.ports, port);
    if (path < 0) { status = path; goto fail; }
    PortInfoHandle *info;
    if ((status = gp.port_info_list_get_info(gp.ports, path, &info)) < 0) goto fail;
    if ((status = gp.camera_new(&camera)) < 0) goto fail;
    if ((status = gp.camera_set_abilities(camera, abilities)) < 0) goto fail;
    if ((status = gp.camera_set_port_info(camera, info)) < 0) goto fail;
    if ((status = gp.camera_init(camera, gp.context)) < 0) goto fail;
    return camera;
fail:
    if (camera) gp.camera_unref(camera);
    if (error) *error = status;
    return NULL;
}

void perry_gp_close(void *camera) {
    if (!camera || !perry_gp_load()) return;
    gp.camera_exit(camera, gp.context);
    gp.camera_unref(camera);
}

enum { MAX_DEPTH = 24 };

static int walk(CameraHandle *camera, const char *folder, perry_gp_item item, void *context, int depth) {
    ListHandle *folders, *files;
    if (gp.list_new(&folders) < 0) return -1;
    if (gp.list_new(&files) < 0) { gp.list_free(folders); return -1; }
    int status = gp.camera_folder_list_folders(camera, folder, folders, gp.context);
    if (status >= 0) status = gp.camera_folder_list_files(camera, folder, files, gp.context);
    if (status >= 0) {
        int count = gp.list_count(folders);
        for (int i = 0; i < count; i++) {
            const char *name = NULL;
            if (gp.list_get_name(folders, i, &name) < 0 || !name) continue;
            item(context, folder, name, 1, 0, 0, "");
            if (depth < MAX_DEPTH) {
                char path[4096];
                size_t length = strlen(folder);
                snprintf(path, sizeof path, "%s%s%s", folder, length > 0 && folder[length - 1] == '/' ? "" : "/", name);
                walk(camera, path, item, context, depth + 1);
            }
        }
        count = gp.list_count(files);
        for (int i = 0; i < count; i++) {
            const char *name = NULL;
            if (gp.list_get_name(files, i, &name) < 0 || !name) continue;
            FileInfo info;
            memset(&info, 0, sizeof info);
            uint64_t size = 0;
            int64_t mtime = 0;
            const char *mime = "";
            if (gp.camera_file_get_info(camera, folder, name, &info, gp.context) >= 0) {
                if (info.file.fields & FIELD_SIZE) size = info.file.size;
                if (info.file.fields & FIELD_MTIME) mtime = (int64_t)info.file.mtime;
                if (info.file.fields & FIELD_TYPE) mime = info.file.type;
            }
            item(context, folder, name, 0, size, mtime, mime);
        }
    }
    gp.list_free(folders);
    gp.list_free(files);
    return status < 0 ? status : 0;
}

int perry_gp_walk(void *camera, perry_gp_item item, void *context) {
    if (!camera || !perry_gp_load()) return -1;
    return walk(camera, "/", item, context, 0);
}

int perry_gp_download(void *camera, const char *folder, const char *name, int fd) {
    if (!camera || !perry_gp_load()) return -1;
    FileHandle *file;
    int status = gp.file_new_from_fd(&file, fd);
    if (status < 0) return status;
    status = gp.camera_file_get(camera, folder, name, FILE_TYPE_NORMAL, file, gp.context);
    gp.file_unref(file);
    return status < 0 ? status : 0;
}
