// clang -framework CoreServices -framework CoreFoundation fsevents_runloop.c
#include <CoreServices/CoreServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>

static char file[256], replacement[256];
static int retains, releases, modified, renamed, invalid;
static CFRunLoopRef loop;
static FSEventStreamEventId latest;

static const void *retainInfo(const void *info) { ++retains; return info; }
static void releaseInfo(const void *info) { ++releases; }

static void changed(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                    const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[]) {
    if (info != file || CFRunLoopGetCurrent() != loop) invalid = 1;
    for (size_t i = 0; i < count; ++i) {
        const char *name = ((char **)paths)[i];
        if (ids[i] <= latest || (strcmp(name, file) && strcmp(name, replacement))) invalid = 1;
        if ((flags[i] & kFSEventStreamEventFlagItemRenamed) && !strcmp(name, replacement)) ++renamed;
        latest = ids[i];
        if (flags[i] & kFSEventStreamEventFlagItemModified) {
            if (!(flags[i] & kFSEventStreamEventFlagItemIsFile)) invalid = 1;
            ++modified;
        }
    }
}

static int exercise(int nested) {
    retains = releases = modified = renamed = invalid = 0;
    latest = 0;
    replacement[0] = 0;
    char directory[] = "/tmp/perry-fsevents-XXXXXX";
    if (!mkdtemp(directory)) return 1;
    char child[128];
    snprintf(child, sizeof(child), "%s/Notes", directory);
    if (nested && mkdir(child, 0700)) return 11;
    const char *parent = nested ? child : directory;
    snprintf(file, sizeof(file), "%s/settings.json", parent);
    FILE *output = fopen(file, "w");
    if (!output) return 2;
    CFStringRef path = CFStringCreateWithCString(NULL, directory, kCFStringEncodingUTF8);
    const void *values[] = { path };
    CFArrayRef roots = CFArrayCreate(NULL, values, 1, &kCFTypeArrayCallBacks);
    FSEventStreamContext context = { 0, file, retainInfo, releaseInfo, NULL };
    FSEventStreamRef stream = FSEventStreamCreate(NULL, changed, &context, roots,
        kFSEventStreamEventIdSinceNow, 0, kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer);
    CFRelease(roots);
    CFRelease(path);
    if (!stream || retains != 1) return 3;
    loop = CFRunLoopGetCurrent();
    FSEventStreamScheduleWithRunLoop(stream, loop, kCFRunLoopDefaultMode);
    for (int pass = 1; pass <= 2; ++pass) {
        if (!FSEventStreamStart(stream)) return 4;
        if (write(fileno(output), "x", 1) != 1) return 5;
        for (int i = 0; i < 20 && modified < pass; ++i)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
        if (invalid || modified != pass || FSEventStreamGetLatestEventId(stream) != latest) return 6;
        FSEventStreamStop(stream);
        if (write(fileno(output), "y", 1) != 1) return 7;
    }
    snprintf(replacement, sizeof(replacement), "%s/next.json", parent);
    if (!FSEventStreamStart(stream) || rename(file, replacement)) return 8;
    for (int i = 0; i < 20 && !renamed; ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
    if (invalid || renamed != 1 || modified != 2) return 9;
    FSEventStreamStop(stream);
    FSEventStreamUnscheduleFromRunLoop(stream, loop, kCFRunLoopDefaultMode);
    FSEventStreamInvalidate(stream);
    FSEventStreamRelease(stream);
    fclose(output);
    unlink(replacement);
    if (nested) rmdir(child);
    rmdir(directory);
    return releases == 1 ? 0 : 10;
}

int main(void) {
    int result = exercise(0);
    return result ? result : exercise(1);
}
