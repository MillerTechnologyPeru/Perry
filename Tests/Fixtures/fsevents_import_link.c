// Intel macOS, link CoreServices and CoreFoundation.
#include <CoreServices/CoreServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static char imported[256], shortcut[256], empty[256], direct[256], moved[256];
static int links, created, movedFrom, movedTo, removed, directories, unexpected;

static void changed(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                    const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[]) {
    for (size_t i = 0; i < count; ++i) {
        const char *path = ((char **)paths)[i];
        if (!strcmp(path, imported)) continue;
        if (!strcmp(path, direct) || !strcmp(path, moved)) {
            if (!(flags[i] & kFSEventStreamEventFlagItemIsSymlink) ||
                (flags[i] & (kFSEventStreamEventFlagItemIsFile | kFSEventStreamEventFlagItemIsDir)))
                unexpected = 1;
            if (flags[i] & kFSEventStreamEventFlagItemCreated) ++created;
            if (flags[i] & kFSEventStreamEventFlagItemRenamed) {
                if (!strcmp(path, direct)) ++movedFrom;
                else ++movedTo;
            }
            if (flags[i] & kFSEventStreamEventFlagItemRemoved) ++removed;
            continue;
        }
        if (!strcmp(path, empty)) {
            if (!(flags[i] & kFSEventStreamEventFlagItemIsDir) ||
                !(flags[i] & kFSEventStreamEventFlagItemCreated) ||
                (flags[i] & (kFSEventStreamEventFlagItemIsFile | kFSEventStreamEventFlagItemIsSymlink)))
                unexpected = 1;
            ++directories;
            continue;
        }
        if (strcmp(path, shortcut) || !(flags[i] & kFSEventStreamEventFlagItemIsSymlink) ||
            !(flags[i] & kFSEventStreamEventFlagItemCreated) ||
            (flags[i] & (kFSEventStreamEventFlagItemIsDir | kFSEventStreamEventFlagItemIsFile)))
            unexpected = 1;
        ++links;
    }
}

int main(void) {
    char base[] = "/tmp/perry-import-XXXXXX";
    char project[128], target[128], staged[128], linkPath[256], folder[256], outside[256];
    if (!mkdtemp(base)) return 1;
    snprintf(project, sizeof(project), "%s/project", base);
    snprintf(target, sizeof(target), "%s/target", base);
    snprintf(staged, sizeof(staged), "%s/staged", base);
    snprintf(linkPath, sizeof(linkPath), "%s/shortcut", staged);
    snprintf(imported, sizeof(imported), "%s/imported", project);
    snprintf(shortcut, sizeof(shortcut), "%s/imported/shortcut", project);
    snprintf(folder, sizeof(folder), "%s/empty", staged);
    snprintf(empty, sizeof(empty), "%s/imported/empty", project);
    snprintf(outside, sizeof(outside), "%s/outside", target);
    if (mkdir(project, 0700) || mkdir(target, 0700) || mkdir(staged, 0700) ||
        mkdir(folder, 0700) || symlink(target, linkPath)) return 2;

    CFStringRef name = CFStringCreateWithCString(NULL, project, kCFStringEncodingUTF8);
    const void *paths[] = { name };
    CFArrayRef roots = CFArrayCreate(NULL, paths, 1, &kCFTypeArrayCallBacks);
    FSEventStreamRef stream = FSEventStreamCreate(NULL, changed, NULL, roots,
        kFSEventStreamEventIdSinceNow, 0, kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer);
    CFRelease(roots);
    CFRelease(name);
    if (!stream) return 3;
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    FSEventStreamScheduleWithRunLoop(stream, loop, kCFRunLoopDefaultMode);
    if (!FSEventStreamStart(stream) || rename(staged, imported)) return 4;
    for (int i = 0; i < 20 && (!links || !directories); ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
    snprintf(direct, sizeof(direct), "%s/direct", project);
    if (symlink(target, direct)) return 7;
    for (int i = 0; i < 20 && !created; ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
    // A write through the real directory must not appear under shortcut.
    FILE *file = fopen(outside, "w");
    if (!file || write(fileno(file), "x", 1) != 1) return 5;
    fclose(file);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, 0);
    snprintf(moved, sizeof(moved), "%s/moved", project);
    if (rename(direct, moved)) return 8;
    for (int i = 0; i < 20 && (!movedFrom || !movedTo); ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
    if (unlink(moved)) return 9;
    for (int i = 0; i < 20 && !removed; ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
    FSEventStreamStop(stream);
    FSEventStreamUnscheduleFromRunLoop(stream, loop, kCFRunLoopDefaultMode);
    FSEventStreamInvalidate(stream);
    FSEventStreamRelease(stream);
    unlink(outside);
    unlink(shortcut);
    rmdir(empty);
    rmdir(imported);
    rmdir(project);
    rmdir(target);
    rmdir(base);
    return links == 1 && directories == 1 && created == 1 && movedFrom == 1 &&
           movedTo == 1 && removed == 1 && !unexpected ? 0 : 6;
}
