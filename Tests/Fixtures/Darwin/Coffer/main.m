// The parts of CarbonCore a 64-bit Mac app still has through CoreServices:
// the Resource Manager and the File Manager's forks. Makes a resource file
// in a data fork, as an app's own .rsrc files are, and reads it back; and
// reads the sizes of forks, which an app can choose the fork to open by. An
// iOS app has neither. A fork's number and the counts read and written are
// wider in a 64-bit app, so each starts with every bit set. Also clips a
// context to one of the QuickDraw regions Carbon keeps.

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>
#if TARGET_OS_OSX
#import <CoreGraphics/CoreGraphics.h>
#import <CoreServices/CoreServices.h>
#include <dlfcn.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static const ResType greeting = 'GRTG';
static const unsigned char first[] = {5, 'F', 'i', 'r', 's', 't'}, unnamed[] = {0}, missing[] = {1, 'x'};

static void add(const char *text, short identifier, ConstStr255Param name) {
    Handle handle = NULL;
    OSErr error = PtrToHand(text, &handle, strlen(text));
    AddResource(handle, greeting, identifier, name);
    printf("add %d: %d, %d\n", identifier, error, ResError());
}

static void show(const char *label, Handle handle) {
    if (!handle) {
        printf("%s: none, error %d\n", label, ResError());
        return;
    }
    short identifier = 0;
    ResType type = 0;
    Str255 name = {0};
    GetResInfo(handle, &identifier, &type, name);
    printf("%s: '%.*s', %ld bytes, id %d, type is it %d, name '%.*s'\n", label, (int)GetHandleSize(handle), *handle,
           (long)GetHandleSize(handle), identifier, type == greeting, name[0], name + 1);
}

// The folder every user shares, which each domain answers with and is
// always there, and the system's PrivateFrameworks, which only it has.
static void folders(void) {
    const FSVolumeRefNum volumes[] = {kOnSystemDisk, kOnAppropriateDisk, kSystemDomain, kLocalDomain, kNetworkDomain, kUserDomain};
    for (int at = 0; at < 6; at++) {
        FSRef shared, frameworks;
        OSErr first = FSFindFolder(volumes[at], kSharedUserDataFolderType, false, &shared);
        OSErr second = FSFindFolder(volumes[at], kPrivateFrameworksFolderType, false, &frameworks);
        UInt8 path[1024] = "";
        if (!first) FSRefMakePath(&shared, path, sizeof path);
        printf("folders %d: shared %d %s %d", volumes[at], first, strrchr((char *)path, '/') ?: "", access((char *)path, W_OK));
        path[0] = 0;
        if (!second) FSRefMakePath(&frameworks, path, sizeof path);
        printf(", private frameworks %d %s\n", second, path);
    }
}

static void forks(const FSRef *file) {
    HFSUniStr255 data, resource;
    printf("data fork: %d, name length %d\n", FSGetDataForkName(&data), data.length);
    OSErr error = FSGetResourceForkName(&resource);
    printf("resource fork: %d, %s\n", error, [NSString stringWithCharacters:resource.unicode length:resource.length].UTF8String);

    FSIORefNum fork = -1;
    printf("open to write: %d\n", FSOpenFork(file, data.length, data.unicode, fsRdWrPerm, &fork));
    ByteCount count = ~0UL;
    error = FSWriteFork(fork, fsFromStart, 0, 10, "0123456789", &count);
    printf("write: %d, %ld\n", error, (long)count);
    printf("flush: %d\n", FSFlushFork(fork));
    SInt64 size = -1, position = -1;
    error = FSGetForkSize(fork, &size);
    printf("size: %d, %lld\n", error, size);
    char bytes[16] = {0};
    count = ~0UL;
    error = FSReadFork(fork, fsFromStart, 4, 3, bytes, &count);
    printf("read: %d, %ld, %s\n", error, (long)count, bytes);
    error = FSGetForkPosition(fork, &position);
    printf("position: %d, %lld\n", error, position);
    error = FSReadFork(fork, fsAtMark, 0, 10, bytes, &count);
    printf("read to the end: %d, %ld\n", error, (long)count);
    printf("close: %d\n", FSCloseFork(fork));

    FSForkIOParam block;
    memset(&block, 0xFF, sizeof block);
    block.ioCompletion = NULL;
    block.ref = file;
    block.forkNameLength = data.length;
    block.forkName = data.unicode;
    block.permissions = fsRdPerm;
    printf("open by block: %d\n", PBOpenForkSync(&block));
    block.positionMode = fsFromStart;
    block.positionOffset = 2;
    block.requestCount = 5;
    block.buffer = bytes;
    memset(bytes, 0, sizeof bytes);
    error = PBReadForkSync(&block);
    printf("read by block: %d, %u, %s\n", error, block.actualCount, bytes);
    printf("close by block: %d\n", PBCloseForkSync(&block));
}

static void resources(const FSRef *folder) {
    HFSUniStr255 data;
    FSGetDataForkName(&data);
    UniChar name[] = {'C', '.', 'r', 's', 'r', 'c'};
    FSRef file;
    printf("create: %d\n", FSCreateResourceFile(folder, 6, name, kFSCatInfoNone, NULL, data.length, data.unicode, &file, NULL));
    ResFileRefNum before = CurResFile(), opened = -1;
    printf("open: %d\n", FSOpenResourceFile(&file, data.length, data.unicode, fsRdWrPerm, &opened));
    printf("current is it: %d\n", CurResFile() == opened);
    add("hello", 128, first);
    add("good evening", 200, unnamed);
    UpdateResFile(opened);
    printf("update: %d\n", ResError());
    CloseResFile(opened);
    printf("close: %d, current is the one before: %d\n", ResError(), CurResFile() == before);

    printf("open again: %d\n", FSOpenResourceFile(&file, data.length, data.unicode, fsRdPerm, &opened));
    printf("types %d, greetings %d\n", Count1Types(), Count1Resources(greeting));
    show("by id", GetResource(greeting, 128));
    show("by id in this file", Get1Resource(greeting, 200));
    show("by name", Get1NamedResource(greeting, first));
    show("missing by id", Get1Resource(greeting, 999));
    show("missing by name", Get1NamedResource(greeting, missing));
    show("missing by index", Get1IndResource(greeting, 9));
    printf("home: %d\n", HomeResFile(GetResource(greeting, 128)) == opened);
    ResFileRefNum found = -1;
    Boolean inChain = false;
    OSErr error = GetTopResourceFile(&found);
    printf("top: %d, is it %d\n", error, found == opened);
    found = -1;
    Boolean open = FSResourceFileAlreadyOpen(&file, &inChain, &found);
    printf("already open: %d, in the chain %d, is it %d\n", open, inChain, found == opened);
    CloseResFile(opened);
    printf("close again: %d\n", ResError());
}

static void catalog(const char *label, const FSRef *item) {
    struct { FSCatalogInfo info; unsigned char after[8]; } record;
    memset(&record, 0xFF, sizeof record);
    OSErr error = FSGetCatalogInfo(item, kFSCatInfoGettableInfo, &record.info, NULL, NULL, NULL);
    const FileInfo *finder = (const FileInfo *)record.info.finderInfo;
    BOOL folder = (record.info.nodeFlags & kFSNodeIsDirectoryMask) != 0;
    printf("%s: %d, folder %d, mine %d", label, error, folder, ((FSPermissionInfo *)&record.info.permissions)->userID == getuid());
    if (folder) printf(", %u items", record.info.valence);
    else printf(", data %llu, resources %llu, type %x, creator %x", record.info.dataLogicalSize, record.info.rsrcLogicalSize,
                finder->fileType, finder->fileCreator);
    printf(", past the end %s\n", record.after[0] == 0xFF ? "untouched" : "written");
}

// A file's sizes and Finder info, and those of a folder's items together.
static void catalogs(const FSRef *folder, const FSRef *file) {
    catalog("folder", folder);
    catalog("file", file);
    FSCatalogInfo info;
    memset(&info, 0, sizeof info);
    ((FileInfo *)info.finderInfo)->fileType = 'TEXT';
    ((FileInfo *)info.finderInfo)->fileCreator = 'ttxt';
    printf("set: %d\n", FSSetCatalogInfo(file, kFSCatInfoFinderInfo, &info));
    catalog("file with a type", file);

    FSIterator iterator = NULL;
    printf("iterator: %d\n", FSOpenIterator(folder, kFSIterateFlat, &iterator));
    FSCatalogInfo infos[4];
    HFSUniStr255 names[4];
    ItemCount count = 0;
    Boolean changed = false;
    OSErr error = FSGetCatalogInfoBulk(iterator, 4, &count, &changed, kFSCatInfoDataSizes | kFSCatInfoRsrcSizes, infos, NULL, NULL, names);
    printf("bulk: %d, %ld\n", error, (long)count);
    for (int pass = 0; pass < 2; pass++) {
        // In a set order: a folder's is the file system's.
        for (ItemCount index = 0; index < count; index++) {
            NSString *name = [NSString stringWithCharacters:names[index].unicode length:names[index].length];
            if ([name isEqualToString:pass ? @"text" : @"C.rsrc"])
                printf("%s: data more than none %d, resources %llu\n", name.UTF8String, infos[index].dataLogicalSize - 1 < 1000, infos[index].rsrcLogicalSize);
        }
    }
    FSCloseIterator(iterator);
}

// A QuickDraw region clips a context the port's height turned over, wherever
// the port's rectangle is. 64-bit headers have left these out of Carbon.
static void clips(void) {
    void *carbon = dlopen("/System/Library/Frameworks/Carbon.framework/Carbon", RTLD_LAZY);
    Handle (*newRegion)(void) = (Handle (*)(void))dlsym(carbon, "NewRgn");
    void (*setRegion)(Handle, const Rect *) = (void (*)(Handle, const Rect *))dlsym(carbon, "RectRgn");
    void (*disposeRegion)(Handle) = (void (*)(Handle))dlsym(carbon, "DisposeRgn");
    OSStatus (*clip)(CGContextRef, const Rect *, Handle) = (OSStatus (*)(CGContextRef, const Rect *, Handle))dlsym(carbon, "ClipCGContextToRegion");
    if (!newRegion || !setRegion || !disposeRegion || !clip) { printf("no regions\n"); return; }
    const Rect ports[] = {{0, 0, 100, 200}, {-20, -10, 80, 190}, {15, 30, 75, 180}}, inside = {5, 6, 25, 46};
    Handle region = newRegion();
    setRegion(region, &inside);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    for (int index = 0; index < 3; index++) {
        CGContextRef context = CGBitmapContextCreate(NULL, 200, 100, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst);
        int status = clip(context, &ports[index], region);
        CGRect box = CGContextGetClipBoundingBox(context);
        printf("clip in port %d: %d, %g,%g %gx%g\n", index, status, box.origin.x, box.origin.y, box.size.width, box.size.height);
        CGContextRelease(context);
    }
    CGColorSpaceRelease(space);
    disposeRegion(region);
}

int main(void) {
    @autoreleasepool {
        folders();
        clips();
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *text = [path stringByAppendingPathComponent:@"text"];
        [NSData.data writeToFile:text atomically:NO];
        FSRef folder, file;
        printf("folder: %d\n", (int)FSPathMakeRef((const UInt8 *)path.fileSystemRepresentation, &folder, NULL));
        printf("file: %d\n", (int)FSPathMakeRef((const UInt8 *)text.fileSystemRepresentation, &file, NULL));
        forks(&file);
        resources(&folder);
        catalogs(&folder, &file);
        [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
    }
    return 0;
}
#else
int main(void) { return 0; }
#endif
