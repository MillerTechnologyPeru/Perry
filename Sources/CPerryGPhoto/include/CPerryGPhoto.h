#ifndef CPERRYGPHOTO_H
#define CPERRYGPHOTO_H

#include <stdint.h>

// libgphoto2, opened at run time, as ImageCaptureCore's cameras need it.
// Every call but perry_gp_load must come from one thread at a time:
// libgphoto2's context and cameras aren't thread-safe.

/// A camera found: its model and the port it is on ("usb:001,004"), and
/// what libgphoto2 knows of its model.
typedef struct {
    char model[128];
    char port[128];
    int usb_vendor, usb_product, usb_class;
    /// The model's abilities: capture, and deleting, and putting files.
    int can_capture, can_delete, can_upload;
    /// Whether the model is a PTP camera (libgphoto2's ptp2 driver).
    int is_ptp;
    /// Whether the camera is a directory or a mass storage device.
    int is_storage;
} perry_gp_camera;

/// What a walk of a camera's folders finds: a folder or a file, in the
/// folder it is in ("/" or "/store_00010001/DCIM"), with a file's size,
/// modification time and MIME type (empty if not known).
typedef void (*perry_gp_item)(void *context, const char *folder, const char *name, int is_folder, uint64_t size, int64_t mtime, const char *mime);

/// Whether libgphoto2 is there, and has started: opened once.
int perry_gp_load(void);

/// The cameras attached, at most `max`, and how many (-1 if none can be asked).
int perry_gp_detect(perry_gp_camera *cameras, int max);

/// A camera opened by its model and port, or NULL with libgphoto2's error.
void *perry_gp_open(const char *model, const char *port, int *error);
void perry_gp_close(void *camera);

/// Walks the camera's folders, folders before the files in them, calling
/// `item` for each; libgphoto2's error, or 0.
int perry_gp_walk(void *camera, perry_gp_item item, void *context);

/// Writes a file of the camera to the descriptor (not closed); libgphoto2's error, or 0.
int perry_gp_download(void *camera, const char *folder, const char *name, int fd);

#endif
