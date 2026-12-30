---
name: OpenSSL
executable: "openssl"
platform: macos
kind: tool
developer: OpenSSL Project
reports:
  - pr: 1215
    date: 2026-12-30
    perry: "64bd9dfb"
    platform: macos
    cpu: x86_64
    app_version: "3.5.10"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "DYLD_LIBRARY_PATH=<prefix>/lib"
    level: 4
    source: body
    notes: Created a temporary certificate, converted it to DER and exchanged data over TLS 1.3. Both verify and s_client rejected a mismatched hostname.
---

Used the [conda-forge Intel macOS build](https://conda.anaconda.org/conda-forge/osx-64/openssl-3.5.10-hcf23c39_0.conda) with its own libssl and libcrypto dylibs. Set DYLD_LIBRARY_PATH to the package's lib directory and run `python3 Scripts/test-openssl.py .build/debug/perry /path/to/bin/openssl`.

The test compared the converted certificate bytes with Python's PEM decoder.
With the temporary certificate explicitly trusted, verify accepted localhost
and returned 2 for wrong.invalid. The client exchanged messages with a local
Python TLS server and rejected the same hostname mismatch during a second
handshake. The network namespace had only loopback. Public trust stores,
external servers and the package's default configuration were untested.
