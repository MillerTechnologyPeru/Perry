---
name: LibYAML
executable: "run-parser-test-suite"
platform: macos
kind: tool
reports:
  - pr: 1322
    date: 2026-12-31
    perry: "5c286b9f"
    platform: macos
    cpu: x86_64
    app_version: "0.2.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    args:
      - "--strict"
    level: 5
    source: body
    notes: All 14 upstream Intel tools matched native Linux output and status, including Unicode round trips, nesting limits and invalid input.
---

### LibYAML 0.2.7 on Intel macOS

Everything tested worked in strict mode. The compatibility entry uses
the upstream run-parser-test-suite executable. The report covers the
shared library through all 14 command-line programs supplied in the
release's tests directory. It covers the same version as
[Darling's LibYAML entry](https://appdb.darlinghq.org/software/LibYAML).

I used the [upstream source archive](https://github.com/yaml/libyaml/releases/download/0.2.7/yaml-0.2.7.tar.gz)
with SHA-256 `0c39256b8be0fc689f5c7bfdea1bc9f3fb1fd648468fd3cc6fd375e09ffb6f13`.
With the Darwin submodule initialized, Clang, Debian LLD 19 and Perry
built, run `python3 Scripts/test-libyaml.py /path/to/yaml-0.2.7`.
Set LD64_LLD to a macOS-capable linker if needed. The linker bundled
with the Linux Swift toolchain here did not support macOS.

The script cross-compiles the unmodified C sources for x86_64 macOS 11
with Darwin's headers and generated link stubs. Each Mach-O executable
loads libyaml-0.2.dylib next to it. Native Linux builds from the same
sources supply the comparison output. The test compares standard output
and error byte for byte and checks exit codes.

The version, reader and nesting checks passed. The scanner, parser and
loader reported 46 tokens, 29 events and two documents. Anchors,
aliases, Unicode and multiline values survived an event round trip.
Both UTF-16 byte orders gave the same events as UTF-8. A 12,288-item
sequence parsed completely. Both reformatters and both deconstructors
produced parseable output. Malformed YAML and invalid UTF-8 returned
status 1 with the expected diagnostics.
