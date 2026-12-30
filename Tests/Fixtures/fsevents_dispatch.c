// clang -framework CoreServices -framework CoreFoundation fsevents_dispatch.c
#include <CoreServices/CoreServices.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static dispatch_semaphore_t received;
static char key, directory[256], file[256];
static void *result;

static void changed(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                    const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[]) {
    for (size_t i = 0; i < count; ++i) {
        if (strcmp(((char **)paths)[i], info) || !ids[i]) continue;
        if (info == file && !(flags[i] & kFSEventStreamEventFlagItemModified)) continue;
        if (info == directory && (flags[i] & kFSEventStreamEventFlagItemModified)) continue;
        result = dispatch_get_specific(&key);
        dispatch_semaphore_signal(received);
    }
}

int main(void) {
    char root[] = "/tmp/perry-dispatch-XXXXXX";
    if (!mkdtemp(root)) return 1;
    snprintf(directory, sizeof(directory), "%s/", root);
    snprintf(file, sizeof(file), "%s/settings.json", root);
    FILE *output = fopen(file, "w");
    if (!output) return 2;
    CFStringRef path = CFStringCreateWithCString(NULL, root, kCFStringEncodingUTF8);
    const void *values[] = { path };
    CFArrayRef roots = CFArrayCreate(NULL, values, 1, &kCFTypeArrayCallBacks);
    received = dispatch_semaphore_create(0);
    for (int pass = 0; pass < 2; ++pass) {
        char *expected = pass ? file : directory;
        FSEventStreamContext context = { 0, expected, NULL, NULL, NULL };
        FSEventStreamRef stream = FSEventStreamCreate(NULL, changed, &context, roots,
            kFSEventStreamEventIdSinceNow, 0, pass ? kFSEventStreamCreateFlagFileEvents : 0);
        if (!stream) return 3;
        dispatch_queue_t queue = dispatch_queue_create("perry.changes", NULL);
        dispatch_queue_set_specific(queue, &key, expected, NULL);
        FSEventStreamSetDispatchQueue(stream, queue);
        dispatch_release(queue);
        if (!FSEventStreamStart(stream)) return 4;
        if (write(fileno(output), "x", 1) != 1) return 5;
        if (dispatch_semaphore_wait(received, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC))) return 6;
        if (result != expected) return 7;
        FSEventStreamStop(stream);
        FSEventStreamSetDispatchQueue(stream, NULL);
        if (write(fileno(output), "y", 1) != 1) return 8;
        if (!dispatch_semaphore_wait(received, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20))) return 9;
        FSEventStreamInvalidate(stream);
        FSEventStreamRelease(stream);
    }
    CFRelease(roots);
    CFRelease(path);
    dispatch_release(received);
    fclose(output);
    unlink(file);
    rmdir(root);
    return 0;
}
