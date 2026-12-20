#!/usr/bin/env python3
"""Combine the verified build artifacts and write the two distribution archives."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys


def main():
    root, revision = Path(sys.argv[1]), sys.argv[2]
    intel, = root.glob("Perry-*-amd64")
    arm, = root.glob("Perry-*-arm64")
    info = [json.loads((tool / "build-info.json").read_text()) for tool in (intel, arm)]
    if any(item["revision"] != revision for item in info):
        raise ValueError("payload revision mismatch")
    version = info[0]["version"]
    if info[1]["version"] != version or [item["architecture"] for item in info] != ["amd64", "arm64"]:
        raise ValueError("payload version or architecture mismatch")
    for directory in ("bin", "bin32", "swift-runtime", "licenses"):
        shutil.copytree(intel / directory, arm / "x86" / directory, symlinks=True)
    output = root / "dist"
    output.mkdir()
    sums = []
    for tool, architecture in ((intel, "amd64"), (arm, "arm64")):
        archive = output / f"Perry-{version}-linux-{architecture}.tar.xz"
        subprocess.run(["tar", "-I", "xz -T0 -3", "-cf", str(archive), "-C", str(root), tool.name], check=True)
        with archive.open("rb") as data:
            digest = hashlib.file_digest(data, "sha256").hexdigest()
        sums.append(f"{digest}  {archive.name}\n")
    (output / "SHA256SUMS").write_text("".join(sums))


if __name__ == "__main__":
    main()
