#!/usr/bin/env python3
"""Run the offline Intel macOS fixture with a packaged or source-built libssh2."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DARWIN = ROOT / "Darwin"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("prefix", type=Path, help="Intel macOS prefix with OpenSSL and optional libssh2")
    parser.add_argument("--source", type=Path, help="build libssh2 1.11.2_DEV from this source tree")
    args = parser.parse_args()
    prefix = args.prefix.resolve()
    clang = os.environ.get("CLANG", "clang")
    linker = os.environ.get("LD64_LLD") or shutil.which("ld64.lld-19") or "ld64.lld"
    perry = Path(os.environ.get("PERRY", ROOT / ".build/debug/perry")).resolve()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        sdk = work / "sdk"
        sdk.mkdir()
        subprocess.run([sys.executable, DARWIN / "Scripts/sysroot-stubs.py",
                        DARWIN / "Sysroot/exports", sdk], check=True)
        headers = args.source.resolve() if args.source else prefix
        compile_c = [clang, "-target", "x86_64-apple-macos11", "-isysroot", DARWIN / "Sysroot",
                     "-I", headers / "include", "-O1", "-c"]
        link = [linker, "-arch", "x86_64", "-platform_version", "macos", "11", "11",
                "-L", sdk / "usr/lib", "-lSystem"]
        library = prefix / "lib/libssh2.1.dylib"
        if args.source:
            src = headers / "src"
            # Use the upstream source list, excluding files included by other units.
            section = (src / "Makefile.inc").read_text().split("CSOURCES =", 1)[1].split("HHEADERS =", 1)[0]
            sources = [src / name for name in re.findall(r"^\s*([\w-]+\.c)\b", section, re.M)]
            features = "UNISTD_H INTTYPES_H SYS_SELECT_H SYS_UIO_H SYS_IOCTL_H SYS_TIME_H SYS_UN_H O_NONBLOCK"
            (work / "libssh2_config.h").write_text("".join(f"#define HAVE_{f} 1\n" for f in features.split()))
            subprocess.run([*compile_c, "-I", src, "-I", prefix / "include", "-I", work,
                            "-DLIBSSH2_OPENSSL", "-DHAVE_CONFIG_H", *sources], cwd=work, check=True)
            library = work / library.name
            subprocess.run([*link, "-dylib", "-install_name", "@rpath/" + library.name,
                            prefix / "lib/libcrypto.3.dylib", *sorted(work.glob("*.o")),
                            "-o", library], check=True)
        obj = work / "fixture.o"
        subprocess.run([*compile_c, ROOT / "Tests/Fixtures/libssh2-offline.c", "-o", obj], check=True)
        tool = work / "libssh2-offline"
        subprocess.run([*link, library, obj, "-o", tool], check=True)
        env = dict(os.environ, DYLD_LIBRARY_PATH=f"{library.parent}:{prefix / 'lib'}")
        subprocess.run([perry, tool], env=env, timeout=30, check=True)


if __name__ == "__main__":
    main()
