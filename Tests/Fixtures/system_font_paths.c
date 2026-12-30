// Intel macOS ABI. Run with DejaVu Sans and Mono installed on Linux,
// no native SFNS files and no Darwin root. Pass the expected font paths.
#include "darwin.h"

extern int access(const char *, int);
extern int open(const char *, int, ...);
extern long read(int, void *, unsigned long);
extern int close(int);
extern size_t fread(void *, size_t, size_t, FILE *);
extern int fclose(FILE *);
extern int memcmp(const void *, const void *, unsigned long);

static int check(const char *path, const char *expected) {
    unsigned char actual[128], reference[128];
    if (access(path, 4) || !access(path, 2)) return 1; // R_OK, W_OK
    int fd = open(path, 0);
    if (fd < 0 || read(fd, actual, sizeof actual) != sizeof actual || close(fd)) return 2;
    FILE *file = fopen(expected, "rb");
    if (!file || fread(reference, 1, sizeof reference, file) != sizeof reference || fclose(file)) return 3;
    if (memcmp(reference, actual, sizeof actual)) return 4;
    file = fopen(path, "rb");
    if (!file || fread(actual, 1, sizeof actual, file) != sizeof actual || fclose(file)) return 5;
    if (memcmp(reference, actual, sizeof actual)) return 6;
    if (open(path, 1) >= 0 || open(path, 2) >= 0 || fopen(path, "r+")) return 7;
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 3) return 20;
    int result = check("/System/Library/Fonts/SFNS.ttf", argv[1]);
    if (result) return result;
    result = check("/System/Library/Fonts/SFNSMono.ttf", argv[2]);
    return result ? 10 + result : 0;
}
