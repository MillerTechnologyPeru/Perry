// Intel macOS. Build this file twice as dylibs with -DRESULT=11 and
// -DRESULT=22 under Frameworks/{First,Second}.framework/Versions/A/.
// Give each its versioned @rpath install name and an unversioned symlink.
// Link the test executable with -rpath @executable_path/Frameworks.
#ifdef RESULT
int framework_result(void) { return RESULT; }
#else
extern void *dlopen(const char *, int);
extern void *dlsym(void *, const char *);
extern int dlclose(void *);

static int result(void *handle) {
    int (*value)(void) = dlsym(handle, "framework_result");
    return value ? value() : -1;
}

int main(void) {
    void *first = dlopen("First.framework/First", 2);
    if (!first || result(first) != 11) return 1;
    void *second = dlopen("Second.framework/Second", 2);
    if (!second || result(second) != 22 || result(first) != 11) return 2;
    void *again = dlopen("@rpath/Second.framework/Second", 2);
    if (!again || result(again) != 22) return 3;
    if (dlopen("Missing.framework/Missing", 2)) return 4;
    if (dlclose(again) || dlclose(second) || dlclose(first)) return 5;
    return 0;
}
#endif
