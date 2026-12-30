// Intel macOS. hw.pagesize is a quad but also accepts an int destination.
extern int sysctlbyname(const char *, void *, unsigned long *, void *, unsigned long);

int main(void) {
    unsigned long length = 0;
    if (sysctlbyname("hw.pagesize", 0, &length, 0, 0) || length != 8) return 1;
    long long wide = 0;
    if (sysctlbyname("hw.pagesize", &wide, &length, 0, 0) || length != 8 || wide != 4096) return 2;

    int pair[2] = {0, 123};
    length = sizeof(pair[0]);
    if (sysctlbyname("hw.pagesize", pair, &length, 0, 0)) return 3;
    if (length != sizeof(pair[0]) || pair[0] != wide || pair[1] != 123) return 4;

    length = 2;
    if (!sysctlbyname("hw.pagesize", pair, &length, 0, 0)) return 5;
    return 0;
}
