// Intel macOS, link AppKit, Foundation, UniformTypeIdentifiers and libobjc. Perry has no
// registered handlers for content types in an isolated profile.
typedef void *Object;
extern Object const UTTypePlainText;
extern Object objc_getClass(const char *);
extern void *sel_registerName(const char *);
extern void objc_msgSend(void);
#define send0(o, s) ((Object (*)(Object, void *))objc_msgSend)(o, sel_registerName(s))
#define send1(o, s, a) ((Object (*)(Object, void *, Object))objc_msgSend)(o, sel_registerName(s), a)

int main(void) {
    Object workspace = send0(objc_getClass("NSWorkspace"), "sharedWorkspace");
    if (!workspace || !UTTypePlainText) return 1;
    if (send1(workspace, "URLForApplicationToOpenContentType:", UTTypePlainText)) return 2;
    Object apps = send1(workspace, "URLsForApplicationsToOpenContentType:", UTTypePlainText);
    if (!apps) return 3;
    return ((unsigned long (*)(Object, void *))objc_msgSend)(apps, sel_registerName("count")) != 0;
}
