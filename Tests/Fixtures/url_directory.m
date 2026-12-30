// The Intel Foundation overlay exposes URL as a resilient Swift value.
// Run with a fresh home that has no Downloads directory.
@interface NSURL
- (id)path;
- (const char *)UTF8String;
- (void)release;
@end
extern int access(const char *, int);
extern id __attribute__((swiftcall)) bridge(void * __attribute__((swift_context)))
    __asm__("_$s10Foundation3URLV19_bridgeToObjectiveCSo5NSURLCyF");
extern void __attribute__((swiftcall)) directoryURL(
    void * __attribute__((swift_indirect_result)), unsigned long, unsigned long,
    const void *, _Bool, void * __attribute__((swift_context)),
    void ** __attribute__((swift_error_result)))
    __asm__("_$s10Foundation3URLV3for2in14appropriateFor6createACSo21NSSearchPathDirectoryV_So0hI10DomainMaskVACSgSbtKcfC");

int main(void) {
    unsigned long result[64], relative[64] = {0};
    void *error = 0;
    for (int create = 0; create <= 1; create++) {
        directoryURL(result, 15, 1, relative, create, 0, &error);
        if (error) return 1;
        id url = bridge(result);
        const char *path = [[url path] UTF8String];
        if (!path || (access(path, 0) == 0) != create) return 2;
        [url release];
    }
    directoryURL(result, 9999, 1, relative, 0, 0, &error);
    return error ? 0 : 3;
}
