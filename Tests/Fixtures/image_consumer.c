// Intel macOS. Link CoreGraphics, CoreFoundation and ImageIO.
typedef void *Ref;
typedef unsigned long Size;
typedef struct {
    Size (*put)(void *, const void *, Size);
    void (*release)(void *);
} Callbacks;
extern Ref CFStringCreateWithCString(Ref, const char *, unsigned);
extern Ref CFDataCreate(Ref, const unsigned char *, long);
extern void CFRelease(Ref);
extern Ref CGColorSpaceCreateDeviceRGB(void);
extern Ref CGBitmapContextCreate(void *, Size, Size, Size, Size, Ref, unsigned);
extern Ref CGBitmapContextCreateImage(Ref);
extern Ref CGDataConsumerCreate(void *, const Callbacks *);
extern void CGDataConsumerRelease(Ref);
extern Ref CGImageDestinationCreateWithDataConsumer(Ref, Ref, Size, Ref);
extern void CGImageDestinationAddImage(Ref, Ref, Ref);
extern _Bool CGImageDestinationFinalize(Ref);
extern Ref CGImageSourceCreateWithData(Ref, Ref);
extern _Bool CGImageDestinationCopyImageSource(Ref, Ref, Ref, Ref *);

typedef struct {
    unsigned char bytes[2048];
    Size count, limit;
    int released;
} Sink;

static Size put(void *info, const void *bytes, Size count) {
    Sink *s = info;
    if (count > 7) count = 7;
    if (count > s->limit - s->count) count = s->limit - s->count;
    for (Size i = 0; i < count; i++) s->bytes[s->count++] = ((const unsigned char *)bytes)[i];
    return count;
}

static void release(void *info) { ((Sink *)info)->released++; }

static Ref destination(Sink *sink, Ref type) {
    Callbacks callbacks = {put, release};
    Ref consumer = CGDataConsumerCreate(sink, &callbacks);
    Ref dest = CGImageDestinationCreateWithDataConsumer(consumer, type, 1, 0);
    CGDataConsumerRelease(consumer);
    return dest;
}

int main(void) {
    Ref type = CFStringCreateWithCString(0, "public.png", 0x08000100);
    Ref space = CGColorSpaceCreateDeviceRGB();
    unsigned char pixel[] = {255, 0, 0, 255};
    Ref bitmap = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, 1);
    Ref image = CGBitmapContextCreateImage(bitmap);
    if (!image || CGImageDestinationCreateWithDataConsumer(0, type, 1, 0)) return 1;

    Sink png = {.limit = sizeof(png.bytes)};
    Ref dest = destination(&png, type);
    if (!dest || png.released) return 2;
    CGImageDestinationAddImage(dest, image, 0);
    if (!CGImageDestinationFinalize(dest) || png.count < 8 || png.bytes[0] != 137) return 3;
    CFRelease(dest);
    if (png.released != 1) return 4;

    Sink shortWrite = {.limit = 10};
    dest = destination(&shortWrite, type);
    CGImageDestinationAddImage(dest, image, 0);
    if (CGImageDestinationFinalize(dest) || shortWrite.count != 10) return 5;
    CFRelease(dest);

    Ref data = CFDataCreate(0, png.bytes, png.count);
    Ref source = CGImageSourceCreateWithData(data, 0);
    Sink copy = {.limit = sizeof(copy.bytes)};
    dest = destination(&copy, type);
    if (!CGImageDestinationCopyImageSource(dest, source, 0, 0) || copy.count != png.count) return 6;
    for (Size i = 0; i < copy.count; i++) if (copy.bytes[i] != png.bytes[i]) return 7;
    CFRelease(dest);
    CFRelease(source);
    CFRelease(data);
    CFRelease(image);
    CFRelease(bitmap);
    CFRelease(space);
    CFRelease(type);
    return 0;
}
