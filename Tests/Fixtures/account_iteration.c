// Intel macOS. Run with files-only account lookup and these private fixtures:
// passwd:
// tester:x:1000:1000:Test User:/home/tester:/bin/sh
// reader:x:1001:1001:Sample Reader:/home/reader:/bin/sh
// group:
// editors:x:1000:tester
// readers:x:1001:reader,tester

struct user {
    char *name, *password;
    unsigned uid, gid;
    long change;
    char *class_name, *gecos, *home, *shell;
    long expire;
};
struct group {
    char *name, *password;
    unsigned gid;
    char **members;
};
extern void setpwent(void), endpwent(void), setgrent(void), endgrent(void);
extern struct user *getpwent(void);
extern struct group *getgrent(void);
extern int strcmp(const char *, const char *);

int main(void) {
    for (int pass = 0; pass < 2; pass++) {
        setpwent();
        setgrent();
        if (!getpwent() || !getgrent()) return 7;
        setpwent();
        setgrent();
        struct user *user = getpwent();
        struct group *group = getgrent();
        if (!user || strcmp(user->name, "tester") || user->uid != 1000 || user->gid != 1000) return 1;
        if (user->change || user->expire || strcmp(user->class_name, "") ||
            strcmp(user->gecos, "Test User") || strcmp(user->home, "/home/tester") ||
            strcmp(user->shell, "/bin/sh")) return 2;
        if (!group || strcmp(group->name, "editors") || group->gid != 1000) return 3;
        user = getpwent();
        group = getgrent();
        if (!user || strcmp(user->name, "reader") || getpwent()) return 4;
        if (!group || strcmp(group->name, "readers") || !group->members ||
            !group->members[0] || strcmp(group->members[0], "reader") ||
            !group->members[1] || strcmp(group->members[1], "tester") || group->members[2]) return 5;
        if (getgrent()) return 6;
        endgrent();
        endpwent();
    }
    return 0;
}
