---
name: curl
executable: "curl"
platform: macos
kind: tool
developer: curl project
reports:
  - pr: 1214
    date: 2026-12-30
    perry: "058b0db4"
    platform: macos
    cpu: x86_64
    app_version: "8.14.1"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    level: 4
    source: body
    notes: Verified certificate rejection, trusted HTTPS redirects, gzip decoding, binary upload, HTTP errors and redirected progress.
---

Tested the standalone Intel executable from [conda-forge](https://conda.anaconda.org/conda-forge/osx-64/curl-8.14.1-h5dec5d8_0.conda) with Perrycurl and host libcurl 8.14.1.

Run `python3 Scripts/test-curl.py .build/debug/perry /path/to/mac/curl` with Python 3 and openssl installed. The loopback server uses a temporary certificate. curl rejects it with exit 60 before receiving the certificate via `--cacert`. It follows a redirect, decompresses 4096 bytes and uploads the same bytes with PUT. The test checks write-out on both streams, HTTP 404 with exit 22 and a file transfer with a redirected progress meter. External sites and proxies were untested.
