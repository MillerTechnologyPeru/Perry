// Intel macOS, link AppKit, Foundation, UniformTypeIdentifiers and libobjc.
// Optionally supply the expected HTTPS handler's desktop file path.
typedef void *Object;
extern Object const UTTypePlainText;
extern Object objc_getClass(const char *);
extern void *sel_registerName(const char *);
extern void objc_msgSend(void);
#define send0(o, s) ((Object (*)(Object, void *))objc_msgSend)(o, sel_registerName(s))
#define send1(o, s, a) ((Object (*)(Object, void *, Object))objc_msgSend)(o, sel_registerName(s), a)

static unsigned long count(Object array) {
    return ((unsigned long (*)(Object, void *))objc_msgSend)(array, sel_registerName("count"));
}

static Object string(const char *text) {
    return ((Object (*)(Object, void *, const char *))objc_msgSend)(
        objc_getClass("NSString"), sel_registerName("stringWithUTF8String:"), text);
}

int main(int argc, char **argv) {
    Object workspace = send0(objc_getClass("NSWorkspace"), "sharedWorkspace");
    if (!workspace || !UTTypePlainText) return 1;
    if (send1(workspace, "URLForApplicationToOpenContentType:", UTTypePlainText)) return 2;
    Object apps = send1(workspace, "URLsForApplicationsToOpenContentType:", UTTypePlainText);
    if (!apps) return 3;
    if (count(apps)) return 4;
    Object url = send1(objc_getClass("NSURL"), "URLWithString:", string("perry-test-unregistered://example/"));
    if (!url || send1(workspace, "URLForApplicationToOpenURL:", url)) return 5;
    apps = send1(workspace, "URLsForApplicationsToOpenURL:", url);
    if (!apps || count(apps)) return 6;

    url = send1(objc_getClass("NSURL"), "URLWithString:", string("https://example.org/"));
    if (!url) return 7;
    Object handler = send1(workspace, "URLForApplicationToOpenURL:", url);
    apps = send1(workspace, "URLsForApplicationsToOpenURL:", url);
    if (!apps || count(apps) != (handler ? 1 : 0)) return 8;
    if (handler && !((signed char (*)(Object, void *, Object))objc_msgSend)(
        apps, sel_registerName("containsObject:"), handler)) return 9;
    if (argc == 2 && (!handler || !((signed char (*)(Object, void *, Object))objc_msgSend)(
        send0(handler, "path"), sel_registerName("isEqualToString:"), string(argv[1])))) return 10;

    const char *selector = "preferredFilenameExtensionForType:";
    Object docx = send1(workspace, selector, string("org.openxmlformats.wordprocessingml.document"));
    if (!docx || !((signed char (*)(Object, void *, Object))objc_msgSend)(
        docx, sel_registerName("isEqualToString:"), string("docx"))) return 11;
    if (send1(workspace, selector, string("public.data"))) return 12;
    if (send1(workspace, selector, string("org.example.unknown"))) return 13;
    return 0;
}
