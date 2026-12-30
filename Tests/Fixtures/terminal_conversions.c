// Intel macOS, link libSystem. Exercise ncurses imports in the C locale.
typedef __WCHAR_TYPE__ wchar_t;
typedef __SIZE_TYPE__ size_t;
struct ttyent;
struct ttyent *getttynam(const char *);
int mbtowc(wchar_t *, const char *, size_t);
size_t wcsrtombs(char *, const wchar_t **, size_t, void *);

int main(void) {
    if (getttynam("perry-nonexistent-terminal")) return 1;
    wchar_t ch;
    if (mbtowc(&ch, "x", 1) != 1 || ch != L'x') return 2;
    if (mbtowc(&ch, "", 1) != 0 || ch != 0) return 3;

    const wchar_t *text = L"term", *cursor = text;
    char bytes[5] = {0, 0, 0, 0, '!'};
    if (wcsrtombs(0, &cursor, 0, 0) != 4 || cursor != text) return 4;
    if (wcsrtombs(bytes, &cursor, 2, 0) != 2 || cursor != text + 2) return 5;
    if (wcsrtombs(bytes + 2, &cursor, 3, 0) != 2 || cursor) return 6;
    if (bytes[0] != 't' || bytes[1] != 'e' || bytes[2] != 'r' || bytes[3] != 'm' || bytes[4]) return 7;
    return 0;
}
