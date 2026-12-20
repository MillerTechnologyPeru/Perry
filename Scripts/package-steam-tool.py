#!/usr/bin/env python3
"""Assemble a relocatable Steam Runtime 4 compatibility tool in a Linux build image."""
import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
SNAPSHOT = "4.0.20261007.263973"
PLATFORM_MANIFEST_SHA256 = {
    "amd64": "d1440b5050c90961d03e51242052c4919b7293e73c7d2602373e6a8a10d06d86",
    "arm64": "093689a9f0682c351ad0885d54be9fdbd712dd0d8615429de3228339b3749dd8",
}
ARCH = {"amd64": ("x86_64-linux-gnu", "Advanced Micro Devices X86-64"),
        "arm64": ("aarch64-linux-gnu", "AArch64"),
        "i386": ("i386-linux-gnu", "Intel 80386")}
REQUIRED = ("PerrySystem", "Perryobjc", "PerryFoundation", "PerryAppKit",
            "PerryCoreGraphics", "PerryQuartzCore", "PerryCarbon",
            "Perrydispatch", "PerryCXX", "PerryStdCXX", "Perrysteam_api",
            "PerryOpenGL", "PerryAudioToolbox", "PerryAVFoundation")
RUNTIME_LOADED = (
    "libffi.so.8", "libopenal.so.1", "libSDL3.so.0", "libGL.so.1",
    "libEGL.so.1", "libGLESv2.so.2", "libGLESv1_CM.so.1",
    "libgstreamer-1.0.so.0", "libgstapp-1.0.so.0",
    "libWPEWebKit-2.0.so.1", "libWPEBackend-fdo-1.0.so.1",
    "libwpe-1.0.so.1", "libwayland-server.so.0", "libjavascriptcoregtk-4.1.so.0",
    "libdns_sd.so.1", "libcups.so.2",
)
# Steam's driver and libc stack is supplied by the selected runtime.
HOST_LIBS = re.compile(r"^(ld-linux|lib(c|m|pthread|dl|rt|resolv|util|anl|nss_.*)\.so)")


def run(*args):
    return subprocess.check_output(args, text=True)


def elf(path):
    with path.open("rb") as stream:
        return stream.read(4) == b"\x7fELF"


def runtime_libraries(path, triplet):
    with gzip.open(path, "rt") as manifest:
        return {Path(line.split()[0]).name for line in manifest
                if line.startswith(f"./files/lib/{triplet}/") or
                line.startswith(f"./files/usr/lib/{triplet}/")}


def require(path):
    if not path.is_file():
        raise ValueError(f"required file missing: {path}")
    return path


def copy_file(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)


class Payload:
    def __init__(self, arch, destination, build, sysroot, manifest, licenses):
        self.triplet, self.machine = ARCH[arch]
        self.arch = arch
        self.destination = destination
        self.build = build
        self.sysroot = sysroot
        self.lib = sysroot / "usr/lib" / self.triplet
        self.swift = sysroot / "usr/lib/swift/linux"
        self.baseline = runtime_libraries(manifest, self.triplet)
        if not self.baseline:
            raise ValueError(f"runtime manifest contains no {self.triplet} libraries")
        self.libraries = {}
        self.pending = []
        self.licenses = licenses
        self.debian_packages = set()

    def copy_elf(self, source, relative=None):
        relative = relative or source.name
        target = self.destination / relative
        if target.exists():
            return
        if not elf(source) or self.machine not in run("readelf", "-h", str(source)):
            raise ValueError(f"wrong ELF architecture: {source} ({self.arch})")
        copy_file(source, target)
        rpath = os.path.relpath(self.destination, target.parent)
        subprocess.run(["patchelf", "--set-rpath", "$ORIGIN" if rpath == "." else "$ORIGIN/" + rpath,
                        str(target)], check=True)
        self.pending.append(target)
        self.libraries[str(relative)] = str(source)
        if self.sysroot == Path("/") and str(source).startswith("/usr/"):
            package = subprocess.run(["dpkg-query", "-S", str(source.resolve())],
                                     text=True, capture_output=True)
            for line in package.stdout.splitlines():
                self.debian_packages.add(line.split(": ", 1)[0])

    def library(self, name, private=False):
        if (self.destination / name).exists():
            return
        if not private and (name in self.baseline or HOST_LIBS.match(name)):
            return
        paths = [self.build, self.lib, self.lib / "pulseaudio", self.lib / "openblas-pthread",
                 self.swift, self.sysroot / "lib" / self.triplet]
        for directory in paths:
            source = directory / name
            if source.is_file():
                self.copy_elf(source, name)
                return
        raise ValueError(f"{self.arch}: no source for required library {name}")

    def dependency_closure(self):
        while self.pending:
            target = self.pending.pop()
            for name in run("patchelf", "--print-needed", str(target)).splitlines():
                self.library(name)

    def build_payload(self):
        self.destination.mkdir()
        loader = "perry32" if self.arch == "i386" else "perry"
        self.copy_elf(require(self.build / loader), loader + ".bin" if self.arch == "i386" else loader)
        for name in REQUIRED + (("PerryQuickTime",) if self.arch == "i386" else ()):
            require(self.build / f"lib{name}.so")
        for source in sorted(self.build.glob("libPerry*.so")):
            self.copy_elf(source)
        extension = self.build / "webkit-extensions"
        if extension.is_dir():
            for source in extension.glob("*.so"):
                self.copy_elf(source, f"webkit-extensions/{source.name}")
        if (self.build / "libPerryWebExtension.so").is_file() and not (self.destination / "webkit-extensions/libPerryWebExtension.so").exists():
            self.copy_elf(self.build / "libPerryWebExtension.so", "webkit-extensions/libPerryWebExtension.so")
        if self.arch != "i386":
            self.copy_elf(require(self.build / "perry-shader-prepare"))
            subprocess.run(["clang", "-shared", "-fPIC", "-O2", "-Wall", "-o",
                            str(self.destination / "libperry-steam-shim.so"),
                            str(ROOT / "Steam/perry-steam-shim.c"), "-ldl"], check=True)
            self.pending.append(self.destination / "libperry-steam-shim.so")
            self.library("libmetal2vulkan.so", private=True)
        flags = ["--target=i686-linux-gnu", f"--sysroot={self.sysroot}"] if self.arch == "i386" else []
        if flags:
            gcc = next(self.sysroot.glob("usr/lib/gcc/*/*/crtbegin.o")).parent
            flags += [f"--gcc-install-dir={gcc}", "-fuse-ld=lld"]
        subprocess.run(["clang", *flags, "-shared", "-fPIC", "-O2", "-Wall", "-o",
                        str(self.destination / "libperry-media-shim.so"),
                        str(ROOT / "Steam/perry-media-shim.c"), "-ldl"], check=True)
        self.pending.append(self.destination / "libperry-media-shim.so")
        for name in ("libperry-sqlite3.so",):
            self.library(name, private=True)
        for source in sorted(self.lib.glob("libperry-*.so*")):
            self.copy_elf(source)
        for source in sorted(self.swift.glob("*.so")):
            self.copy_elf(source)
        require(self.destination / "libswiftCore.so")
        for name in RUNTIME_LOADED:
            self.library(name)
        for source in sorted((self.lib / "gstreamer-1.0").glob("*.so")):
            self.copy_elf(source, f"gstreamer-1.0/{source.name}")
        scanner = self.lib / "gstreamer1.0/gstreamer-1.0/gst-plugin-scanner"
        self.copy_elf(require(scanner), "gst-plugin-scanner")
        webkit = self.lib / "wpe-webkit-2.0"
        for name in ("WPEWebProcess", "WPENetworkProcess", "WPEGPUProcess",
                     "injected-bundle/libWPEInjectedBundle.so"):
            self.copy_elf(require(webkit / name), f"webkit-2.0/{name}")
        for name in ("bwrap", "xdg-dbus-proxy"):
            self.copy_elf(require(self.sysroot / "usr/bin" / name), f"webkit-2.0/{name}")
        copy_file(ROOT / "Steam/perry-wpe-bwrap", self.destination / "webkit-2.0/perry-wpe-bwrap")
        resources = self.sysroot / "usr/share/wpe-webkit-2.0"
        if resources.is_dir():
            shutil.copytree(resources, self.destination / "webkit-resources")
        self.dependency_closure()
        if self.arch == "i386":
            wrapper = self.destination / "perry32"
            wrapper.write_text('#!/bin/sh\nhere=$(dirname "$(readlink -f "$0")")\n'
                               'export LD_LIBRARY_PATH="$here${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"\n'
                               'exec "$here/perry32.bin" "$@"\n')
            wrapper.chmod(0o755)
        if self.sysroot != Path("/"):
            notice_root = self.sysroot / "usr/share/doc"
            for copyright in sorted(notice_root.glob("*/copyright")):
                if copyright.is_file():
                    copy_file(copyright, self.licenses / f"{copyright.parent.name}.copyright")
            inventory = self.sysroot / "debian-packages.tsv"
            if inventory.is_file():
                copy_file(inventory, self.licenses / "debian-packages-i386.tsv")
        else:
            (self.licenses / f"debian-packages-{self.arch}.tsv").write_text(run("dpkg-query", "-W"))
        for package in sorted(self.debian_packages):
            name = package.split(":")[0]
            copyright = self.sysroot / "usr/share/doc" / name / "copyright"
            if copyright.is_file():
                copy_file(copyright, self.licenses / f"{name}.copyright")
        (self.destination / "libraries.json").write_text(json.dumps(self.libraries, indent=2) + "\n")


def vdf(out, version, arch):
    runtime = "4185400" if arch == "arm64" else "4183110"
    (out / "toolmanifest.vdf").write_text(
        f'"manifest"\n{{\n  "version" "2"\n  "commandline" "/perry-steam %verb%"\n'
        f'  "require_tool_appid" "{runtime}"\n  "compatmanager_layer_name" "perry"\n}}\n')
    (out / "compatibilitytool.vdf").write_text(
        '"compatibilitytools"\n{\n  "compat_tools"\n  {\n'
        f'    "Perry-{version}-{arch}"\n    {{\n      "install_path" "."\n'
        f'      "display_name" "Perry {version} ({arch})"\n'
        '      "from_oslist" "macos"\n      "to_oslist" "linux"\n    }\n  }\n}\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arch", choices=("amd64", "arm64"), required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--build", type=Path, required=True)
    parser.add_argument("--darwin-runtime", type=Path, required=True)
    parser.add_argument("--runtime-manifest", type=Path, required=True)
    parser.add_argument("--i386-build", type=Path)
    parser.add_argument("--i386-sysroot", type=Path)
    parser.add_argument("--intel-payload", type=Path,
                        help="unpacked, same-revision amd64 compatibility tool")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--native-stage", action="store_true", help="prepare native ARM64 files for CI assembly")
    options = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9._-]+", options.version):
        parser.error("invalid version")
    if options.arch == "amd64" and not (options.i386_build and options.i386_sysroot):
        parser.error("amd64 requires the i386 build and sysroot")
    if options.arch == "arm64" and not (options.intel_payload or options.native_stage):
        parser.error("arm64 requires the same-revision AMD64 payload")
    with options.runtime_manifest.open("rb") as manifest:
        digest = hashlib.file_digest(manifest, "sha256").hexdigest()
    if digest != PLATFORM_MANIFEST_SHA256[options.arch]:
        raise ValueError("Steam Runtime 4 platform manifest checksum mismatch")
    out = options.output
    out.mkdir(parents=True)
    licenses = out / "licenses"
    licenses.mkdir()
    copy_file(ROOT / "LICENSE", out / "LICENSE")
    copy_file(ROOT / "Steam/perry-steam", out / "perry-steam")
    if (ROOT / "Steam/README.md").is_file():
        copy_file(ROOT / "Steam/README.md", out / "README.md")
    native = Payload(options.arch, out / "bin", options.build, Path("/"),
                     options.runtime_manifest, licenses)
    native.build_payload()
    if options.arch == "amd64":
        Payload("i386", out / "bin32", options.i386_build, options.i386_sysroot,
                options.runtime_manifest, licenses).build_payload()
    elif options.intel_payload:
        intel = options.intel_payload
        metadata = json.loads((intel / "build-info.json").read_text())
        if metadata["revision"] != options.revision or metadata["architecture"] != "amd64":
            raise ValueError("Intel payload is from a different revision or architecture")
        for directory in ("bin", "bin32", "swift-runtime", "licenses"):
            shutil.copytree(intel / directory, out / "x86" / directory, symlinks=True)
    if not any(options.darwin_runtime.rglob("libswiftCore.dylib")):
        raise ValueError("Darwin Swift runtime is incomplete")
    shutil.copytree(options.darwin_runtime, out / "swift-runtime", symlinks=True)
    metal_license = Path("/usr/share/doc/metal2vulkan")
    shutil.copytree(metal_license, licenses / "metal2vulkan")
    copy_file(require(Path("/usr/share/swift/LICENSE.txt")), licenses / "Swift-LICENSE.txt")
    copy_file(require(Path("/usr/share/doc/libllvm19/copyright")), licenses / "LLVM-copyright")
    (licenses / "source-availability.txt").write_text(
        "Perry: https://github.com/MillerTechnologyPeru/Perry at " + options.revision + "\n"
        "Linux Swift: https://github.com/swiftlang/swift/tree/swift-6.4.3-RELEASE\n"
        "Darwin Swift: https://github.com/swiftlang/swift/tree/swift-6.4.2-RELEASE\n"
        "LLVM libc++ and libc++abi: https://github.com/llvm/llvm-project/tree/llvmorg-19.1.7\n"
        "SQLite: https://www.sqlite.org/2026/sqlite-autoconf-3540000.tar.gz\n"
        "Swift cmark: https://github.com/swiftlang/swift-cmark/tree/437611671145d47e6d9679761b8a5987766f4ae5\n"
        "LZFSE: https://github.com/lzfse/lzfse/tree/lzfse-1.0\n"
        "metal2vulkan (LGPL-3.0-or-later): https://github.com/MillerTechnologyPeru/metal2vulkan/tree/2db299f83d1887fb9ee229d838f848351d87d802\n"
        "Debian trixie sources: https://deb.debian.org/debian/pool/\n")
    (out / "architecture").write_text(options.arch + "\n")
    (out / "version").write_text(options.version + "\n")
    (out / "build-info.json").write_text(json.dumps({
        "architecture": options.arch, "version": options.version, "revision": options.revision,
        "steam_runtime": SNAPSHOT, "platform_manifest_sha256": digest,
        "swift": run("swift", "--version").strip(),
    }, indent=2) + "\n")
    vdf(out, options.version, options.arch)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"package-steam-tool: {error}")
