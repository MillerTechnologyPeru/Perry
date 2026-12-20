#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <ColorSync/ColorSync.h>
#include <assert.h>
#include <string.h>
#include <stdio.h>

struct ReadState { const unsigned char *bytes; size_t length; size_t position; int released; };

static size_t readBytes(void *context, void *bytes, size_t count) {
    struct ReadState *state = context;
    size_t remaining = state->length - state->position;
    if (count > remaining) count = remaining;
    memcpy(bytes, state->bytes + state->position, count);
    state->position += count;
    return count;
}

static size_t readAt(void *context, void *bytes, off_t position, size_t count) {
    struct ReadState *state = context;
    if (position < 0 || (size_t)position >= state->length) return 0;
    size_t remaining = state->length - (size_t)position;
    if (count > remaining) count = remaining;
    memcpy(bytes, state->bytes + position, count);
    return count;
}

static void rewindBytes(void *context) { ((struct ReadState *)context)->position = 0; }
static void releaseInfo(void *context) { ((struct ReadState *)context)->released++; }
static void releaseBytes(void *context, const void *bytes, size_t length) {
    struct ReadState *state = context;
    assert(bytes == state->bytes && length == state->length);
    state->released++;
}

static void verifyProvider(CGDataProviderRef provider, const unsigned char *bytes, size_t length) {
    assert(provider);
    assert(CGDataProviderGetTypeID() == CFGetTypeID(provider));
    CFDataRef copy = CGDataProviderCopyData(provider);
    assert(copy && CFDataGetLength(copy) == (CFIndex)length);
    assert(memcmp(CFDataGetBytePtr(copy), bytes, length) == 0);
    CFRelease(copy);
}

int main(void) {
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef display = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CGColorSpaceRef device = CGColorSpaceCreateDeviceRGB();
    assert(srgb && display && device);
    assert(CGColorSpaceGetTypeID() == CFGetTypeID(srgb));
    assert(CGColorSpaceGetTypeID() != CGDataProviderGetTypeID());
    assert(CGColorSpaceGetTypeID() != CGPathGetTypeID());
    assert(CGContextGetTypeID() != CGImageGetTypeID());
    assert(CGColorSpaceGetModel(srgb) == kCGColorSpaceModelRGB && CGColorSpaceGetNumberOfComponents(srgb) == 3);
    assert(CFEqual(CGColorSpaceGetName(srgb), kCGColorSpaceSRGB));
    assert(CGColorSpaceIsWideGamutRGB(display) && !CGColorSpaceIsWideGamutRGB(srgb));
    assert(!CGColorSpaceUsesExtendedRange(srgb) && CGColorSpaceSupportsOutput(srgb));
    assert(CGColorSpaceCreateWithName(CFSTR("missing space")) == NULL);
    CFStringRef deviceName = CGColorSpaceCopyName(device);
    assert(deviceName && CFEqual(deviceName, CFSTR("kCGColorSpaceDeviceRGB")));
    CFRelease(deviceName);
    assert(CGColorSpaceCopyICCData(device) == NULL);
    CGColorSpaceRef extended = CGColorSpaceCreateExtendedLinearized(srgb);
    assert(extended && CGColorSpaceUsesExtendedRange(extended));
    assert(CFEqual(CGColorSpaceGetName(extended), kCGColorSpaceExtendedLinearSRGB));
    CGColorSpaceRef standard = CGColorSpaceCreateCopyWithStandardRange(extended);
    assert(standard && CFEqual(CGColorSpaceGetName(standard), kCGColorSpaceLinearSRGB));
    CGColorSpaceRef pq = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3_PQ);
    assert(pq && CGColorSpaceIsHDR(pq) && CGColorSpaceIsPQBased(pq) && CGColorSpaceUsesITUR_2100TF(pq));

    unsigned char colors[] = {1, 2, 3, 4, 5, 6};
    CGColorSpaceRef indexed = CGColorSpaceCreateIndexed(srgb, 1, colors);
    assert(indexed && CGColorSpaceGetModel(indexed) == kCGColorSpaceModelIndexed);
    assert(CGColorSpaceGetColorTableCount(indexed) == 2);
    unsigned char restored[6] = {0};
    CGColorSpaceGetColorTable(indexed, restored);
    assert(memcmp(colors, restored, sizeof(colors)) == 0);
    assert(CGColorSpaceGetBaseColorSpace(indexed) == srgb);
    CFPropertyListRef plist = CGColorSpaceCopyPropertyList(indexed);
    CGColorSpaceRef restoredSpace = CGColorSpaceCreateWithPropertyList(plist);
    assert(restoredSpace && CGColorSpaceGetColorTableCount(restoredSpace) == 2);
    CFRelease(plist);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGColorSpaceRef pattern = CGColorSpaceCreatePattern(gray);
    assert(pattern && CGColorSpaceGetNumberOfComponents(pattern) == 1 && CGColorSpaceGetBaseColorSpace(pattern) == gray);

    CFDataRef icc = CGColorSpaceCopyICCData(srgb);
    assert(icc && CFDataGetLength(icc) >= 132);
    CGColorSpaceRef profile = CGColorSpaceCreateWithICCData(icc);
    assert(profile && CGColorSpaceGetNumberOfComponents(profile) == 3);
    CGDataProviderRef profileProvider = CGDataProviderCreateWithCFData(icc);
    CGColorSpaceRef based = CGColorSpaceCreateICCBased(3, NULL, profileProvider, NULL);
    assert(based && CGColorSpaceGetNumberOfComponents(based) == 3);
    CGDataProviderRelease(profileProvider);
    ColorSyncProfileRef sync = ColorSyncProfileCreate(icc, NULL);
    assert(sync);
    CGColorSpaceRef imported = CGColorSpaceCreateWithColorSyncProfile(sync, NULL);
    assert(imported && CGColorSpaceGetNumberOfComponents(imported) == 3);
    CGColorSpaceRelease(imported);
    CFRelease(sync);
    CFRelease(icc);

    struct ReadState raw = {colors, sizeof(colors), 0, 0};
    CGDataProviderRef provider = CGDataProviderCreateWithData(&raw, colors, sizeof(colors), releaseBytes);
    verifyProvider(provider, colors, sizeof(colors));
    CGDataProviderRelease(provider);
    assert(raw.released == 1);

    struct ReadState sequential = {colors, sizeof(colors), 0, 0};
    CGDataProviderSequentialCallbacks callbacks = {0, readBytes, NULL, rewindBytes, releaseInfo};
    provider = CGDataProviderCreateSequential(&sequential, &callbacks);
    verifyProvider(provider, colors, sizeof(colors));
    CGDataProviderRelease(provider);
    assert(sequential.released == 1);

    struct ReadState direct = {colors, sizeof(colors), 0, 0};
    CGDataProviderDirectCallbacks directCallbacks = {0, NULL, NULL, readAt, releaseInfo};
    provider = CGDataProviderCreateDirect(&direct, sizeof(colors), &directCallbacks);
    verifyProvider(provider, colors, sizeof(colors));
    assert(CGDataProviderGetInfo(provider) == &direct);
    CGDataProviderRelease(provider);
    assert(direct.released == 1);

    CGColorSpaceRelease(based); CGColorSpaceRelease(profile); CGColorSpaceRelease(pattern);
    CGColorSpaceRelease(gray); CGColorSpaceRelease(restoredSpace); CGColorSpaceRelease(indexed);
    CGColorSpaceRelease(pq); CGColorSpaceRelease(standard); CGColorSpaceRelease(extended);
    CGColorSpaceRelease(device); CGColorSpaceRelease(display); CGColorSpaceRelease(srgb);
    puts("CoreGraphics color spaces and data providers ABI passed");
}
