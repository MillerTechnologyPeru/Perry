// Darwin dirname returns its own buffer. A launcher may reuse or release
// the executable path before constructing a sibling framework path.
extern char *dirname(const char *);
extern int strcmp(const char *, const char *);

int main(void) {
    char path[] = "/Example.app/Contents/MacOS/Example";
    char *directory = dirname(path);
    if (!directory || strcmp(path, "/Example.app/Contents/MacOS/Example")) return 1;
    path[1] = 'X';
    if (strcmp(directory, "/Example.app/Contents/MacOS")) return 2;
    if (strcmp(dirname("/Example///Contents//"), "/Example")) return 3;
    if (strcmp(dirname("/Example"), "/")) return 4;
    if (strcmp(dirname("Example"), ".")) return 5;
    return 0;
}
