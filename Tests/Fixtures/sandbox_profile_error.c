// Intel macOS, link libSystem. Perry cannot enforce a Darwin profile.
// No sandbox request should report success, even in continue mode.
extern int sandbox_init_with_parameters(const char *, unsigned long long, const char *const *, char **);
extern void sandbox_free_error(char *);

int main(void) {
    const char *parameters[] = {"TEST", "value", 0};
    const char *profile = "(version 1)(deny default)";
    char *first = 0, *second = 0;
    if (sandbox_init_with_parameters(profile, 0, parameters, &first) != -1) return 1;
    if (!first || !*first) return 2;
    if (sandbox_init_with_parameters(profile, 0, 0, &second) != -1) return 3;
    if (!second || !*second || second == first) return 4;
    sandbox_free_error(first);
    sandbox_free_error(second);
    if (sandbox_init_with_parameters(profile, 0, parameters, 0) != -1) return 5;
    return 0;
}
