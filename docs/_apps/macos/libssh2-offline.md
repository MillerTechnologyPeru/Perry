---
name: libssh2
executable: "libssh2-offline"
platform: macos
kind: tool
developer: libssh2 project
reports:
  - pr: 1328
    date: 2026-12-31
    perry: "48eef908"
    platform: macos
    cpu: x86_64
    app_version: "1.11.2_DEV"
    hardware: x86_64 cloud VM
    os: Debian 13
    env:
      - "DYLD_LIBRARY_PATH=<library directories>"
    level: 3
    source: body
    notes: Offline session and host record tests passed with 1.11.2_DEV and 1.11.1. Strict loading stopped in libcrypto at _getcontext.
---

### Intel macOS offline checks

Perry ran the libssh2-offline test executable with two x86_64 Mach-O
libraries. The entry uses a Perry test client to exercise the library.
The [Darling report](https://appdb.darlinghq.org/software/libssh2)
lists 1.11.2_DEV. The development version label matches, but the
upstream revision used by Darling is unknown.

I used [libssh2 at 2f9e833](https://github.com/libssh2/libssh2/tree/2f9e833ec463c6d12ca48916b6aada9fb121e140)
and the [packaged 1.11.1 library](https://conda.anaconda.org/conda-forge/osx-64/libssh2-1.11.1-h9ff038e_3.conda).
The development build used OpenSSL without compression. Both used the
Intel [OpenSSL 3.5.10 package](https://conda.anaconda.org/conda-forge/osx-64/openssl-3.5.10-hcf23c39_0.conda).
The packaged build also used [libzlib 1.3.2](https://conda.anaconda.org/conda-forge/osx-64/libzlib-1.3.2-ha1762fc_4.conda).

With the Darwin submodule initialized, Clang, Debian LLD 19 and Perry
built, extract the three osx-64 packages under a common prefix. Run
these commands with the upstream source checkout in a separate directory.

```sh
python3 Scripts/test-libssh2.py "$prefix" --source "$source"
python3 Scripts/test-libssh2.py "$prefix"
```

In an isolated network namespace both runs returned zero. Each verified
the loaded version, session initialization, nonblocking mode, timeout
and teardown. A public test host record round-tripped byte for byte.
The library reported a mismatch for a changed key and a missing host
after deletion. No personal host files, private keys or agents were used.

Strict loading stopped in libcrypto.3.dylib at the missing libSystem
symbol `_getcontext` (exit 127). Level 3 covers the offline paths only.
SSH handshakes, authentication and file transfer remain untested.
