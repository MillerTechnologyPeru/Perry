// Exercise the wide string imports of RoboFont's embedded Python in the C locale.
typedef __WCHAR_TYPE__ wchar_t;
extern wchar_t *wcsrchr(const wchar_t *, wchar_t);
extern wchar_t *wcstok(wchar_t *, const wchar_t *, wchar_t **);
extern int wcscmp(const wchar_t *, const wchar_t *);
extern int wcscoll(const wchar_t *, const wchar_t *);
extern unsigned long wcsxfrm(wchar_t *, const wchar_t *, unsigned long);

int main(void) {
    wchar_t path[] = L"/Fonts/Ω.ufo";
    if (wcsrchr(path, L'/') != path + 6 || wcsrchr(path, L'Ω') != path + 7) return 1;
    if (wcsrchr(path, 0) != path + 12 || wcsrchr(path, L':')) return 2;

    wchar_t names[] = L"A::B", *p = 0, *q = 0;
    if (wcstok(path, L"/", &p) != path + 1 || wcstok(names, L":", &q) != names) return 3;
    if (wcstok(0, L"/", &p) != path + 7 || wcstok(0, L":", &q) != names + 3) return 4;
    if (wcstok(0, L"/", &p) || wcstok(0, L":", &q)) return 5;

    wchar_t a[8], b[8];
    if (wcsxfrm(a, L"Font", 8) != 4 || wcsxfrm(b, L"Glyph", 8) != 5) return 6;
    if (wcscoll(L"Font", L"Glyph") >= 0 || wcscmp(a, b) >= 0) return 7;
    return 0;
}
