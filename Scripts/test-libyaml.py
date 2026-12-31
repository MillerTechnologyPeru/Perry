#!/usr/bin/env python3
"""Build LibYAML 0.2.7's upstream tools as Intel Mach-O executables and compare to Linux.

Usage: python3 Scripts/test-libyaml.py /path/to/yaml-0.2.7
Requires Clang, ld64.lld, the Darwin submodule and a built Perry loader and libSystem.
Set PERRY, CLANG or LD64_LLD to override the executable paths.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DARWIN = ROOT / "Darwin"
PERRY = os.environ.get("PERRY", ROOT / ".build/debug/perry")
LIBRARY = "api reader scanner parser loader writer emitter dumper".split()
SAMPLE = """---
base: &defaults {name: "café", count: 42}
alias: *defaults
list:
  - "東京"
  - 'two'
notes: |
  first
  second
...
---
[true, null, 3.25]
"""


def build(source, work, tools):
    clang = os.environ.get("CLANG", "clang")
    # Some Linux Swift toolchains ship an ld64.lld without macOS support.
    linker = os.environ.get("LD64_LLD") or shutil.which("ld64.lld-19") or "ld64.lld"
    sdk = work / "sdk"
    sdk.mkdir()
    subprocess.run([sys.executable, DARWIN / "Scripts/sysroot-stubs.py",
                    DARWIN / "Sysroot/exports", sdk], check=True)
    flags = ["-O2", "-I", source / "include", "-DYAML_VERSION_MAJOR=0", "-DYAML_VERSION_MINOR=2",
             "-DYAML_VERSION_PATCH=7", '-DYAML_VERSION_STRING="0.2.7"']
    sources = [source / "src" / (name + ".c") for name in LIBRARY]
    sources += [source / "tests" / (name + ".c") for name in tools]
    objects = [name + ".o" for name in LIBRARY]
    host, mac = work / "host", work / "mac"
    host.mkdir()
    mac.mkdir()
    subprocess.run([clang, *flags, "-c", *sources], cwd=host, check=True)
    subprocess.run([clang, "-target", "x86_64-apple-macos11", "-isysroot", DARWIN / "Sysroot",
                    *flags, "-c", *sources], cwd=mac, check=True)
    link = [linker, "-arch", "x86_64", "-platform_version", "macos", "11", "11",
            "-L", sdk / "usr/lib", "-lSystem"]
    library = "libyaml-0.2.dylib"
    subprocess.run([*link, "-dylib", "-install_name", "@loader_path/" + library,
                    "-o", library, *objects], cwd=mac, check=True)
    for name in tools:
        subprocess.run([clang, name + ".o", *objects, "-o", name], cwd=host, check=True)
        subprocess.run([*link, name + ".o", library, "-o", name], cwd=mac, check=True)


def check(work):
    def compare(name, *args, data=b"", status=0):
        def run(command):
            result = subprocess.run([*command, *args], input=data, capture_output=True, timeout=60)
            if result.returncode != status:
                raise RuntimeError(f"{name} exited {result.returncode}, expected {status}: {result.stderr!r}")
            return result.stdout, result.stderr

        expected = run([work / "host" / name])
        actual = run([PERRY, "--strict", work / "mac" / name])
        if actual != expected:
            raise RuntimeError(f"{name} output differs from the native build")
        return actual

    for name in ("test-version", "test-reader", "test-nesting"):
        compare(name)
        print("PASS", name)
    sample = work / "sample.yaml"
    sample.write_bytes(SAMPLE.encode())
    for name in ("run-scanner", "run-parser", "run-loader", "run-emitter", "run-dumper"):
        # Without an option run-parser also treats argv[0] as an input file.
        options = ["--show-error"] if name == "run-parser" else []
        output, _ = compare(name, *options, sample)
        if b"SUCCESS" not in output and b"PASSED" not in output:
            raise RuntimeError(f"{name} reported a failure: {output!r}")
        print("PASS", name)
    parser = "run-parser-test-suite"
    events, _ = compare(parser, data=SAMPLE.encode())
    if events.count(b"+DOC") != 2 or b"=ALI *defaults" not in events:
        raise RuntimeError("Missing document or alias event")
    print("PASS", parser, "two documents, anchors, aliases and Unicode")
    for encoding, bom in (("utf-16-le", b"\xff\xfe"), ("utf-16-be", b"\xfe\xff")):
        if compare(parser, data=bom + SAMPLE.encode(encoding))[0] != events:
            raise RuntimeError(f"{encoding} changed the event stream")
    print("PASS UTF-16 in both byte orders")
    stream = b"- red\n- green\n- blue\n" * 4096
    values, _ = compare(parser, data=stream)
    if values.count(b"=VAL ") != 12288:
        raise RuntimeError("Truncated sequence")
    print("PASS 12,288 entries across multiple input buffers")
    emitted, _ = compare("run-emitter-test-suite", data=events)
    if compare(parser, data=emitted)[0] != events:
        raise RuntimeError("Round trip changed the event stream")
    print("PASS run-emitter-test-suite round trip")
    for name in ("example-reformatter", "example-reformatter-alt",
                 "example-deconstructor", "example-deconstructor-alt"):
        output, _ = compare(name, data=SAMPLE.encode())
        compare(parser, data=output)
        print("PASS", name)
    for bad in (b"bad: [unclosed\n", b"invalid: \xff\n"):
        _, error = compare(parser, data=bad, status=1)
        if b"Parse error" not in error:
            raise RuntimeError("Missing parse error")
    print("PASS malformed YAML and invalid UTF-8 diagnostics and exit status")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path)
    source = cli.parse_args().source.resolve()
    version = (source / "configure.ac").read_text()
    for part, value in zip(("MAJOR", "MINOR", "PATCH"), (0, 2, 7)):
        if f"m4_define([YAML_{part}], {value})" not in version:
            cli.error("expected the LibYAML 0.2.7 release source")
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        tools = sorted(path.stem for path in (source / "tests").glob("*.c"))
        build(source, work, tools)
        check(work)
