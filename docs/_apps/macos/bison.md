---
name: GNU Bison
executable: "bison"
platform: macos
kind: tool
developer: GNU Project
reports:
  - pr: 933
    date: 2026-12-29
    perry: "73cd3ed4"
    platform: macos
    cpu: x86_64
    app_version: "3.8.2"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    args:
      - "--strict"
    env:
      - "BISON_PKGDATADIR=/workspace/testbison/data"
      - "M4=/workspace/apt/root/usr/bin/m4"
    level: 4
    source: body
    notes: Generates a C parser and header using the packaged skeletons and Linux M4. The compiled parser accepts the specified token sequence and rejects a different one.
---

Set `BISON_PKGDATADIR` to the Intel Sonoma Homebrew bottle's
`share/bison` directory and `M4` to the native GNU M4 executable
(Debian 1.4.19). With this grammar saved as `sum.y`:

```yacc
%{
#include <stdio.h>
int yylex(void) { return getchar(); }
void yyerror(const char *s) { puts(s); }
%}
%%
sum: '2' '+' '3' { puts("accepted"); };
%%
int main(void) { return yyparse(); }
```

Run `perry --strict ./bison -d -o parser.c sum.y` to produce
`parser.c` and `parser.h`. Build with `gcc parser.c -o parser`.
The command `printf 2+3 | ./parser` prints `accepted`, while
`printf 3+2 | ./parser` prints `syntax error` and exits with status 1.
