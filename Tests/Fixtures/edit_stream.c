// Intel macOS, link libedit. Run with writable /tmp and stdin at EOF.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern FILE *rl_instream, *rl_outstream;
extern char *readline(const char *);

int main(void) {
    FILE *source = tmpfile();
    FILE *sink = tmpfile();
    if (!source || !sink) return 1;
    if (fputs("from a file\n", source) < 0) return 2;
    rewind(source);
    rl_instream = source;
    rl_outstream = sink;
    char *line = readline("test> ");
    if (!line || strcmp(line, "from a file")) return 3;
    free(line);
    // Guest reads must still see Darwin streams after the call.
    if (rl_instream != source || rl_outstream != sink) return 4;
    return 0;
}
