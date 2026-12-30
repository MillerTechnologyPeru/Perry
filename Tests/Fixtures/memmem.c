// Intel macOS, link libSystem. Darwin rejects zero-length searches.
typedef unsigned long Size;
extern void *memmem(const void *, Size, const void *, Size);

int main(void) {
    const char bytes[] = {'x', 0, 'a', 0, 'a', 'b'};
    if (memmem(bytes, sizeof(bytes), "\0a", 2) != bytes + 1) return 1;
    if (memmem(bytes, sizeof(bytes), "ab", 2) != bytes + 4) return 2;
    if (memmem(bytes, sizeof(bytes) - 1, "ab", 2)) return 3;
    if (memmem(bytes, sizeof(bytes), bytes, sizeof(bytes)) != bytes) return 4;
    if (memmem(bytes, 1, bytes, 2)) return 5;
    if (memmem(bytes, 0, "x", 1)) return 6;
    if (memmem(bytes, sizeof(bytes), "", 0)) return 7;
    if (memmem(bytes, 0, "", 0)) return 8;
    return 0;
}
