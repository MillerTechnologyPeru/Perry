---
name: Clang
executable: "clang-23"
platform: macos
kind: tool
developer: LLVM Project
reports:
  - pr: 1226
    date: 2026-12-31
    perry: "3e10ba26"
    platform: macos
    cpu: x86_64
    app_version: "23.1.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_TMP=<temporary working directory>"
    level: 4
    source: body
    notes: Clang compiled and linked C11 and C++17, C++20 and C++23 executables. Threads, atomics, exception unwinding and a negative syntax check passed. Full SDK builds remain untested.
---

I used the conda-forge osx-64 builds of clang-23, libclang-cpp23.1,
libllvm23, libcxx and lld at 23.1.7 with zstd 1.6.0, libzlib 1.3.2
and libxml2-16 2.15.4 in one prefix. Both the driver and ld64.lld
were x86_64 Mach-O executables.

From the checkout on Linux with bubblewrap installed, set `prefix` to
that directory and run

```sh
bash Scripts/test-clang.sh .build/debug/perry "$prefix"
```

The script uses small text-based library stubs for the symbols the
examples import. Perry runs the compiler, linker and output programs.
Two threads incremented a C11 atomic counter to 20,000. In each C++
mode the executable allocated and released an array, caught the integer
144 and ran one destructor while unwinding. Clang rejected the final
invalid C source with exit status 1 and identified the undeclared name.

The checks cover these standalone examples. I did not build LLVM from
source or test SDK headers, standard-library containers or large projects.
