// Intel macOS libssh2 smoke test. No network, agent or personal host files.
#include <libssh2.h>
#include <stdio.h>
#include <string.h>

#define CHECK(test) do { if (!(test)) { fprintf(stderr, "Failed at line %d: %s\n", __LINE__, #test); return 1; } } while (0)

// Public test key from libssh2 1.11.1 tests/key_ed25519.pub.
#define KEY "AAAAC3NzaC1lZDI1NTE5AAAAIFEg0II3zbc1yWGhRzIc5KwTRlmx10RQP0sS63+1oMPi"

int main(void) {
    const char *version = libssh2_version(0);
    CHECK(version && !strcmp(version, LIBSSH2_VERSION));
    printf("libssh2 %s\n", version);
    CHECK(libssh2_init(0) == 0);
    LIBSSH2_SESSION *session = libssh2_session_init();
    CHECK(session);
    libssh2_session_set_blocking(session, 0);
    CHECK(!libssh2_session_get_blocking(session));
    libssh2_session_set_timeout(session, 3500);
    CHECK(libssh2_session_get_timeout(session) == 3500);
    puts("PASS session initialization, nonblocking mode and timeout");

    LIBSSH2_KNOWNHOSTS *hosts = libssh2_knownhost_init(session);
    CHECK(hosts);
    const char line[] = "fixture.invalid ssh-ed25519 " KEY " offline\n";
    const int format = LIBSSH2_KNOWNHOST_FILE_OPENSSH;
    CHECK(libssh2_knownhost_readline(hosts, line, strlen(line), format) == 0);
    struct libssh2_knownhost *entry = NULL;
    const int flags = LIBSSH2_KNOWNHOST_TYPE_PLAIN | LIBSSH2_KNOWNHOST_KEYENC_BASE64 |
                      LIBSSH2_KNOWNHOST_KEY_ED25519;
    CHECK(libssh2_knownhost_check(hosts, "fixture.invalid", KEY, strlen(KEY), flags, &entry)
          == LIBSSH2_KNOWNHOST_CHECK_MATCH);
    CHECK(entry);
    char output[256];
    size_t length = 0;
    CHECK(libssh2_knownhost_writeline(hosts, entry, output, sizeof(output), &length, format) == 0);
    CHECK(length == strlen(line) && !memcmp(output, line, length));
    puts("PASS OpenSSH host record import, lookup and byte-for-byte export");

    char other[] = KEY;
    other[sizeof(other) - 2] = 'j';
    CHECK(libssh2_knownhost_check(hosts, "fixture.invalid", other, strlen(other), flags, NULL)
          == LIBSSH2_KNOWNHOST_CHECK_MISMATCH);
    CHECK(libssh2_knownhost_del(hosts, entry) == 0);
    CHECK(libssh2_knownhost_check(hosts, "fixture.invalid", KEY, strlen(KEY), flags, NULL)
          == LIBSSH2_KNOWNHOST_CHECK_NOTFOUND);
    puts("PASS changed key rejected and deleted host absent");
    libssh2_knownhost_free(hosts);
    CHECK(libssh2_session_free(session) == 0);
    libssh2_exit();
    puts("PASS teardown");
    return 0;
}
