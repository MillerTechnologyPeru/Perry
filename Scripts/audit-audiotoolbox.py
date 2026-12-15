#!/usr/bin/env python3
"""Compare public AudioToolbox declarations with a provider's defined symbols.

Generate manifests with sdk-scan on a Mac and an nm listing of the Linux
provider. The SDK manifests and symbol lists should remain outside the repo.
"""
import argparse
import json
import re
from pathlib import Path


def audit(manifest_paths, target, nm_path):
    declarations, exports = set(), set()
    for path in manifest_paths:
        manifest = json.loads(Path(path).read_text())
        if manifest["format"] != 1:
            raise ValueError("unsupported SDK manifest format")
        declarations.update(d["name"] for d in manifest["declarations"]
                            if d["kind"] in ("func", "var") and not d.get("container"))
        for library in manifest["libraries"]:
            for section in library["exports"]:
                if target in section["targets"]:
                    for kind in ("symbols", "weakSymbols", "threadLocalSymbols"):
                        exports.update(section[kind])
    if not exports:
        raise ValueError(f"no exports found for target {target}")
    public = {name for name in declarations if "_" + name in exports}
    defined = set()
    for line in Path(nm_path).read_text().splitlines():
        fields = line.split()
        if len(fields) >= 3 and fields[-2].upper() in ("T", "D", "B", "S", "R", "W", "V"):
            if re.fullmatch(r"_[A-Za-z][A-Za-z0-9_]*", fields[-1]):
                defined.add(fields[-1][1:])
    return public, public & defined, public - defined


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", action="append", required=True)
    parser.add_argument("--target", required=True, help="TAPI target, such as arm64e-macos")
    parser.add_argument("--nm", required=True, help="nm output for the built provider")
    parser.add_argument("--details", action="store_true", help="print missing names")
    args = parser.parse_args()
    public, covered, missing = audit(args.manifest, args.target, args.nm)
    print(f"{args.target}: {len(covered)}/{len(public)} public C exports present; {len(missing)} missing")
    if args.details:
        print("\n".join(sorted(missing)))


if __name__ == "__main__":
    main()
