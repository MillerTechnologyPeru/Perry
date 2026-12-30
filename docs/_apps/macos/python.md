---
name: Python
executable: "python"
platform: macos
kind: tool
developer: Python Software Foundation
reports:
  - pr: 1209
    date: 2026-12-30
    perry: "9537e375"
    platform: macos
    cpu: x86_64
    app_version: "3.15.3"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    level: 3
    source: body
    notes: Scripts, child processes and virtual environments created without pip work. Default venv setup fails at ensurepip and importing readline crashes.
  - pr: 1210
    date: 2026-12-30
    perry: "d1b4ca1c"
    platform: macos
    cpu: x86_64
    app_version: "3.15.3"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "PERRY_TMP=<writable temporary directory>"
    level: 4
    source: body
    notes: Default venv installed pip 26.3.1 offline. pip check, child imports, history persistence and interactive Backspace worked with Linux libedit.so.2.
---

Use the [standalone Intel Mac build](https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.15.3%2B20261215-x86_64-apple-darwin-install_only_stripped.tar.gz)
from the 20261215 release. The executable is x86_64 and sysconfig
reports macosx-10.15-x86_64. The simulated machine in uname is arm64.

### Default virtual environments

Build `Perryedit` alongside the other providers and install Linux
`libedit.so.2` (Debian package `libedit2`). On Linux with bubblewrap, run

```sh
bash Scripts/test-python-venv.sh .build/debug/perry /path/to/python/bin/python3.15
```

The test sets a writable PERRY_TMP and creates the environment with
the default `venv` command. Bundled pip 26.3.1 installed locally and
`pip check` reported no broken requirements. Python replaced an entry
in readline history, saved the file, cleared history and recovered both
entries. Relative and absolute interpreter paths passed the child import
and isolation checks.

In a separate terminal test, typing `abc`, Backspace, `d` and Return
gave `abd` through Python’s `input()`. Remote package installation and
building native extensions remain untested.

### Earlier run without libedit

The original test used `--without-pip`. Previously
the interpreter followed the link back to the base installation and
missed pyvenv.cfg. Both relative and absolute launches now find the
environment. A child process imported a module installed there, and the
base interpreter could not see it.

A separate offline script wrote 100 rows from four worker threads to
UTF-8 CSV, compressed them in a ZIP file and loaded them into SQLite
3.55.0. After reopening the database, the sum of squares from 0 to 99
was 328350. An asyncio worker also completed.

Default virtual environment creation failed during ensurepip. With a
writable PERRY_TMP and PERRY_OS_VERSION=15.0, the installer crashed
after a missing libedit.3.dylib warning. Importing readline alone
reproduced the crash. Interactive editing remains unverified.
