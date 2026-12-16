// A Mac program asks an iPod used as a disk what model it is with SCSI
// commands, through IOKit's SCSITaskDevice user client: INQUIRY's vital
// product data pages from 0xC0 hold a property list describing it. Linux lets
// only root and the disk group send a drive SCSI commands, but an iPod gives
// the same list to a USB vendor request, which the user at the machine may
// make. The commands are answered here from that.

#define _GNU_SOURCE
#include "CPerrySCSI.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __linux__
#include <dirent.h>
#include <fcntl.h>
#include <linux/usbdevice_fs.h>
#include <pthread.h>
#include <sys/ioctl.h>
#include <unistd.h>
#endif

enum { SUCCESS = 0, UNSUPPORTED = (int32_t)0xe00002c7, BAD_ARGUMENT = (int32_t)0xe00002c2 };
enum { GOOD = 0, CHECK_CONDITION = 2, TASK_COMPLETE = 2 };
enum { MAX_DEVICES = 8, CHUNK = 248, FIRST_DATA_PAGE = 0xc2, MAX_DATA = CHUNK * (0x100 - FIRST_DATA_PAGE) };

struct device {
    const void *plugin_table;   // the plug-in's object is its table's address
    const void *device_table;
    char serial[128];
    char revision[16];
    uint8_t *data;              // the property list, once read
    size_t size;
};

struct range { uintptr_t address, length; };

struct task {
    const void *table;
    struct device *device;
    uint32_t references;
    uint8_t cdb[16];
    uint8_t cdb_size;
    struct range *ranges;
    uint8_t range_count;
    uint64_t transferred;
    uint32_t status;
    uint32_t timeout;
    uint32_t attribute;
    void *sense;
    uint8_t sense_size;
};

static void trace(const char *format, ...) __attribute__((format(printf, 1, 2)));

#include <stdarg.h>
static void trace(const char *format, ...) {
    if (!getenv("PERRY_IOKIT_TRACE")) return;
    char line[256];
    va_list arguments;
    va_start(arguments, format);
    vsnprintf(line, sizeof(line), format, arguments);
    va_end(arguments);
    fprintf(stderr, "perry: IOKit: SCSI: %s\n", line);
}

// MARK: - The iPod's description

#ifdef __linux__
static int read_text(const char *directory, const char *file, char *out, size_t size) {
    char path[512];
    snprintf(path, sizeof(path), "/sys/bus/usb/devices/%s/%s", directory, file);
    FILE *stream = fopen(path, "r");
    if (!stream) return 0;
    char *line = fgets(out, (int)size, stream);
    fclose(stream);
    if (!line) return 0;
    out[strcspn(out, "\n")] = 0;
    return 1;
}

/// The usbfs node of the Apple device with `serial`, open for requests.
static int open_usb(const char *serial) {
    DIR *devices = opendir("/sys/bus/usb/devices");
    if (!devices) return -1;
    int descriptor = -1;
    struct dirent *entry;
    while (descriptor < 0 && (entry = readdir(devices))) {
        char vendor[16], found[128], bus[16], number[16], path[64];
        if (!read_text(entry->d_name, "idVendor", vendor, sizeof(vendor)) || strcmp(vendor, "05ac") != 0 ||
            !read_text(entry->d_name, "serial", found, sizeof(found)) || strcmp(found, serial) != 0 ||
            !read_text(entry->d_name, "busnum", bus, sizeof(bus)) ||
            !read_text(entry->d_name, "devnum", number, sizeof(number)))
            continue;
        snprintf(path, sizeof(path), "/dev/bus/usb/%03d/%03d", atoi(bus), atoi(number));
        descriptor = open(path, O_RDWR | O_CLOEXEC);
    }
    closedir(devices);
    return descriptor;
}

/// Reads the list: vendor request 0x40 of the device, value 2, a page of it
/// for each index, until a short one.
static void read_description(struct device *device) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    int descriptor = device->data ? -1 : open_usb(device->serial);
    uint8_t *data = descriptor >= 0 ? malloc(MAX_DATA + 4096) : NULL;
    size_t size = 0;
    for (uint16_t index = 0; data && size < MAX_DATA; index++) {
        struct usbdevfs_ctrltransfer request = {
            .bRequestType = 0xc0, .bRequest = 0x40, .wValue = 2, .wIndex = index,
            .wLength = 4096, .timeout = 2000, .data = data + size,
        };
        int count = ioctl(descriptor, USBDEVFS_CONTROL, &request);
        if (count <= 0) break;
        size += (size_t)count;
        if (count < 4096) break;
    }
    if (descriptor >= 0) close(descriptor);
    if (size) {
        device->data = data;
        device->size = size < MAX_DATA ? size : MAX_DATA;
        trace("description of %zu bytes", device->size);
    } else {
        free(data);
    }
    pthread_mutex_unlock(&lock);
}
#else
static void read_description(struct device *device) { (void)device; }
#endif

// MARK: - Commands

/// INQUIRY's answer in `out` (of at least 256 bytes), or -1 if there is none.
static int inquiry(struct device *device, int vital, uint8_t page, uint8_t *out) {
    memset(out, 0, 256);
    if (!vital) {
        out[1] = 0x80;          // removable
        out[2] = out[3] = 2;
        out[4] = 31;
        memcpy(out + 8, "Apple   ", 8);
        memcpy(out + 16, "iPod            ", 16);
        memset(out + 32, ' ', 4);
        memcpy(out + 32, device->revision, strnlen(device->revision, 4));
        return 36;
    }
    if (!device->data) read_description(device);
    size_t pages = device->data ? (device->size + CHUNK - 1) / CHUNK : 0;
    out[1] = page;
    int length = 0;
    if (page == 0x00) {
        out[4 + length++] = 0x00;
        out[4 + length++] = 0x80;
        out[4 + length++] = 0xc0;
        for (size_t i = 0; i < pages; i++) out[4 + length++] = (uint8_t)(FIRST_DATA_PAGE + i);
    } else if (page == 0x80) {
        length = (int)strnlen(device->serial, sizeof(device->serial));
        memcpy(out + 4, device->serial, (size_t)length);
    } else if (page == 0xc0) {
        for (size_t i = 0; i < pages; i++) out[4 + length++] = (uint8_t)(FIRST_DATA_PAGE + i);
    } else if (page >= FIRST_DATA_PAGE && (size_t)(page - FIRST_DATA_PAGE) < pages) {
        size_t offset = (size_t)(page - FIRST_DATA_PAGE) * CHUNK;
        length = (int)(device->size - offset < CHUNK ? device->size - offset : CHUNK);
        memcpy(out + 4, device->data + offset, (size_t)length);
    } else {
        return -1;
    }
    out[3] = (uint8_t)length;
    return 4 + length;
}

static void execute(struct task *task) {
    const uint8_t *cdb = task->cdb;
    uint8_t answer[256];
    int length = -1;
    if (cdb[0] == 0x00) {
        length = 0;             // TEST UNIT READY
    } else if (cdb[0] == 0x12) {
        length = inquiry(task->device, cdb[1] & 1, cdb[2], answer);
        int allocation = cdb[3] << 8 | cdb[4];
        if (length > allocation) length = allocation;
    }
    trace("command %02x %02x %02x %02x %02x %02x: %d", cdb[0], cdb[1], cdb[2], cdb[3], cdb[4], cdb[5], length);
    task->transferred = 0;
    task->status = length < 0 ? CHECK_CONDITION : GOOD;
    for (int i = 0; length > 0 && i < task->range_count; i++) {
        size_t count = (size_t)length - (size_t)task->transferred;
        if (count > task->ranges[i].length) count = task->ranges[i].length;
        memcpy((void *)task->ranges[i].address, answer + task->transferred, count);
        task->transferred += count;
    }
}

// MARK: - SCSITaskInterface

// The REFIID QueryInterface takes by value is four words.
struct uuid { uint32_t words[4]; };

static uint32_t one_reference(void *self) { (void)self; return 1; }
static int32_t succeed(void) { return SUCCESS; }
static int32_t unsupported(void) { return UNSUPPORTED; }

static int32_t task_query(struct task *task, struct uuid id, void **out) {
    (void)id;
    if (!out) return BAD_ARGUMENT;
    task->references++;
    *out = task;
    return 0;
}
static uint32_t task_retain(struct task *task) { return ++task->references; }
static uint32_t task_release(struct task *task) {
    uint32_t left = --task->references;
    if (!left) {
        free(task->ranges);
        free(task);
    }
    return left;
}
static uint8_t task_active(struct task *task) { (void)task; return 0; }
static int32_t task_set_attribute(struct task *task, uint32_t attribute) { task->attribute = attribute; return SUCCESS; }
static int32_t task_get_attribute(struct task *task, uint32_t *attribute) {
    if (attribute) *attribute = task->attribute;
    return SUCCESS;
}
static int32_t task_set_cdb(struct task *task, const uint8_t *cdb, uint8_t size) {
    if (!cdb || !size || size > sizeof(task->cdb)) return BAD_ARGUMENT;
    memset(task->cdb, 0, sizeof(task->cdb));
    memcpy(task->cdb, cdb, size);
    task->cdb_size = size;
    return SUCCESS;
}
static uint8_t task_cdb_size(struct task *task) { return task->cdb_size; }
static int32_t task_get_cdb(struct task *task, uint8_t *cdb) {
    if (cdb) memcpy(cdb, task->cdb, task->cdb_size);
    return SUCCESS;
}
static int32_t task_set_buffers(struct task *task, const struct range *ranges, uint8_t count, uint64_t length,
                                uint8_t direction) {
    (void)length, (void)direction;
    free(task->ranges);
    task->range_count = 0;
    task->ranges = count && ranges ? malloc(count * sizeof(*ranges)) : NULL;
    if (task->ranges) {
        memcpy(task->ranges, ranges, count * sizeof(*ranges));
        task->range_count = count;
    }
    return SUCCESS;
}
static int32_t task_set_timeout(struct task *task, uint32_t milliseconds) { task->timeout = milliseconds; return SUCCESS; }
static uint32_t task_get_timeout(struct task *task) { return task->timeout; }
static int32_t task_execute(struct task *task, void *sense, uint32_t *status, uint64_t *transferred) {
    execute(task);
    if (sense) memset(sense, 0, 18);
    if (status) *status = task->status;
    if (transferred) *transferred = task->transferred;
    return SUCCESS;
}
static int32_t task_response(struct task *task, uint32_t *response) {
    (void)task;
    if (response) *response = TASK_COMPLETE;
    return SUCCESS;
}
static int32_t task_state(struct task *task, uint32_t *state) {
    (void)task;
    if (state) *state = 3;      // ended
    return SUCCESS;
}
static int32_t task_status(struct task *task, uint32_t *status) {
    if (status) *status = task->status;
    return SUCCESS;
}
static uint64_t task_transferred(struct task *task) { return task->transferred; }
static int32_t task_sense(struct task *task, void *sense) {
    (void)task;
    if (sense) memset(sense, 0, 18);
    return SUCCESS;
}
static int32_t task_set_sense(struct task *task, void *sense, uint8_t size) {
    task->sense = sense, task->sense_size = size;
    return SUCCESS;
}
static int32_t task_reset(struct task *task) {
    task->cdb_size = 0;
    task->transferred = 0;
    task->status = GOOD;
    return SUCCESS;
}

#define F(function) (const void *)(function)
// Each table starts as IUnknown's does, then a version and a revision.
#define VERSION (const void *)(uintptr_t)1

static const void *const task_functions[] = {
    NULL, F(task_query), F(task_retain), F(task_release), VERSION,
    F(task_active), F(task_set_attribute), F(task_get_attribute), F(task_set_cdb), F(task_cdb_size),
    F(task_get_cdb), F(task_set_buffers), F(task_set_timeout), F(task_get_timeout),
    F(unsupported) /* SetTaskCompletionCallback */, F(unsupported) /* ExecuteTaskAsync */, F(task_execute),
    F(unsupported) /* AbortTask */, F(task_response), F(task_state), F(task_status), F(task_transferred),
    F(task_sense), F(task_set_sense), F(task_reset),
};

// MARK: - SCSITaskDeviceInterface and the plug-in

#define DEVICE_OF_PLUGIN(object) ((struct device *)(object))
#define DEVICE_OF_INTERFACE(object) ((struct device *)((char *)(object) - offsetof(struct device, device_table)))

#include <stddef.h>

static uint8_t device_available(void *self) { (void)self; return 1; }

static struct task *device_create_task(void *self) {
    struct task *task = calloc(1, sizeof(*task));
    if (!task) return NULL;
    task->table = task_functions;
    task->device = DEVICE_OF_INTERFACE(self);
    task->references = 1;
    return task;
}

// The plug-in's own interface is asked for by name; anything else a program
// asks an iPod's plug-in for is the device's.
static int is_plugin_interface(struct uuid id) {
    static const uint8_t plugin[16] = {0xc2, 0x44, 0xe8, 0x58, 0x10, 0x9c, 0x11, 0xd4,
                                       0x91, 0xd4, 0x00, 0x50, 0xe4, 0xc6, 0x42, 0x6f};
    return memcmp(&id, plugin, sizeof(plugin)) == 0;
}

static int32_t plugin_query(struct device *device, struct uuid id, void **out) {
    if (!out) return BAD_ARGUMENT;
    *out = is_plugin_interface(id) ? (void *)&device->plugin_table : (void *)&device->device_table;
    return 0;
}

static int32_t interface_query(void *self, struct uuid id, void **out) {
    (void)id;
    if (!out) return BAD_ARGUMENT;
    *out = self;
    return 0;
}

static const void *const plugin_functions[] = {
    NULL, F(plugin_query), F(one_reference), F(one_reference), VERSION,
    F(succeed) /* Probe */, F(succeed) /* Start */, F(succeed) /* Stop */,
};

static const void *const device_functions[] = {
    NULL, F(interface_query), F(one_reference), F(one_reference), VERSION,
    F(device_available), F(succeed) /* AddCallbackDispatcherToRunLoop */,
    F(succeed) /* RemoveCallbackDispatcherFromRunLoop */, F(succeed) /* ObtainExclusiveAccess */,
    F(succeed) /* ReleaseExclusiveAccess */, F(device_create_task),
};

void *perry_scsi_plugin(const char *serial, const char *revision) {
    static struct device devices[MAX_DEVICES];
    static int count;
    for (int i = 0; i < count; i++)
        if (strcmp(devices[i].serial, serial) == 0) return &devices[i].plugin_table;
    if (count == MAX_DEVICES) return NULL;
    struct device *device = &devices[count++];
    device->plugin_table = plugin_functions;
    device->device_table = device_functions;
    snprintf(device->serial, sizeof(device->serial), "%s", serial);
    snprintf(device->revision, sizeof(device->revision), "%s", revision);
    return &device->plugin_table;
}
