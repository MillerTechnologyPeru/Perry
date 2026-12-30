// Intel macOS, link with AVFoundation, AppKit, Foundation and libobjc.
// Resolve by name as a dynamically constructed delegate class does.
typedef struct { void *name; const char *types; } Description;
extern void *objc_getProtocol(const char *);
extern void *sel_registerName(const char *);
extern signed char protocol_conformsToProtocol(void *, void *);
extern Description protocol_getMethodDescription(void *, void *, signed char, signed char);

static int optional(void *protocol, const char *name) {
    void *selector = sel_registerName(name);
    Description method = protocol_getMethodDescription(protocol, selector, 0, 1);
    return method.name == selector && method.types && method.types[0] == 'v'
        && !protocol_getMethodDescription(protocol, selector, 1, 1).name;
}

int main(void) {
    void *video = objc_getProtocol("AVCaptureVideoDataOutputSampleBufferDelegate");
    void *audio = objc_getProtocol("AVCaptureAudioDataOutputSampleBufferDelegate");
    void *menu = objc_getProtocol("NSMenuDelegate");
    void *root = objc_getProtocol("NSObject");
    if (!video || !audio || !menu || !root) return 1;
    if (!protocol_conformsToProtocol(video, root) || !protocol_conformsToProtocol(audio, root)
        || !protocol_conformsToProtocol(menu, root)) return 2;
    const char *output = "captureOutput:didOutputSampleBuffer:fromConnection:";
    const char *drop = "captureOutput:didDropSampleBuffer:fromConnection:";
    if (!optional(video, output) || !optional(video, drop)) return 3;
    if (!optional(audio, output) || protocol_getMethodDescription(audio, sel_registerName(drop), 0, 1).name) return 4;
    if (!optional(menu, "menuWillOpen:") || !optional(menu, "menuDidClose:")) return 5;
    return 0;
}
