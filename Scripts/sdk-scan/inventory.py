#!/usr/bin/env python3
"""Join the current SDK framework declarations with Perry's actual provider map.

Only SDK declarations and linker stub metadata are read. The inventory counts
Objective-C interface/protocol declarations as a scope signal; the SDKScan
manifests supply the target-specific API and ABI coverage requirements.
"""

import argparse
import concurrent.futures
import json
import pathlib
import re
import subprocess
import tempfile

PERRY = pathlib.Path(__file__).resolve().parents[2]
PROVIDER_HEADER = PERRY / "Sources/PerryLoaderCore/provider_names.h"
INTERFACE = re.compile(r"^\s*@interface\s+(\w+)", re.MULTILINE)
PROTOCOL = re.compile(r"^\s*@protocol\s+(\w+)\s*(?=[<\n{])", re.MULTILINE)
INSTALL_NAME = re.compile(r"^install-name:\s*['\"]?([^'\"\n]+)", re.MULTILINE)
TARGETS = re.compile(r"^targets:\s*\[([^\]]+)\]", re.MULTILINE)


def command(arguments, **kwargs):
    return subprocess.run(arguments, check=True, text=True, capture_output=True, **kwargs).stdout


def product_targets():
    package = json.loads(command(["swift", "package", "dump-package"], cwd=PERRY))
    return {product["name"]: product["targets"] for product in package["products"]
            if product["type"].get("library") == ["dynamic"]}


def provider_names(names):
    """Compile the same mapping used by the native loader; no second alias table."""
    source = '''
#include "provider_names.h"
int main(void) {
    char input[4096], output[256];
    while (fgets(input, sizeof(input), stdin)) {
        input[strcspn(input, "\\n")] = 0;
        puts(provider_short_name(input, output, sizeof(output)) ? output : "");
    }
    return ferror(stdin) ? 1 : 0;
}
'''
    with tempfile.TemporaryDirectory(prefix="perry-provider-map-") as directory:
        root = pathlib.Path(directory)
        (root / "mapping.c").write_text(source)
        command(["cc", "-I", str(PROVIDER_HEADER.parent), str(root / "mapping.c"),
                 "-o", str(root / "mapping")])
        output = command([str(root / "mapping")], input="\n".join(names) + "\n")
        return dict(zip(names, output.splitlines(), strict=True))


def sdk_path(platform):
    return pathlib.Path(command(["xcrun", "--sdk", platform, "--show-sdk-path"]).strip())


def framework_dirs(root):
    """Discover public umbrella subframeworks as well as top-level frameworks."""
    if not root.exists():
        return
    visited = set()
    for directory in root.rglob("*.framework"):
        real = directory.resolve()
        if real in visited:
            continue
        visited.add(real)
        if directory.is_dir():
            yield directory


def sdk_frameworks(root, platform):
    for directory in framework_dirs(root):
        name = directory.stem
        candidate = directory / (name + ".tbd")
        if not candidate.exists():
            candidates = sorted(directory.glob("Versions/*/" + name + ".tbd"))
            candidate = next((path for path in candidates if path.exists()), candidate)
        if not candidate.exists():
            continue
        header = candidate.read_text(errors="replace").split("\nexports:", 1)[0].split("\nreexports:", 1)[0]
        install = INSTALL_NAME.search(header)
        targets = TARGETS.search(header)
        if not install or not targets:
            continue
        target_values = [target.strip() for target in targets[1].split(",")]
        if not any(target.endswith("-" + platform) for target in target_values):
            continue
        interfaces, protocols = set(), set()
        headers = directory / "Headers"
        if headers.exists():
            for path in headers.rglob("*.h"):
                text = path.read_text(errors="replace")
                interfaces.update(INTERFACE.findall(text))
                protocols.update(PROTOCOL.findall(text))
        yield {
            "framework": name,
            "install_name": install[1].strip(),
            "platform": platform,
            "targets": sorted(t for t in target_values if t.endswith("-" + platform)),
            "interfaces": sorted(interfaces),
            "protocols": sorted(protocols),
            "has_headers": headers.exists(),
            "private": "/PrivateFrameworks/" in str(directory),
            "directory": str(directory),
        }


def inventory(products):
    mac = sdk_path("macosx")
    ios = sdk_path("iphoneos")
    sim = sdk_path("iphonesimulator")
    locations = [
        (mac, mac / "System/Library", "macos"),
        (ios, ios / "System/Library", "ios"),
        (sim, sim / "System/Library", "ios-simulator"),
        (mac, mac / "System/iOSSupport/System/Library", "maccatalyst"),
        (mac, mac / "System/Library", "maccatalyst"),
    ]
    frameworks = {}
    for sdk, root, platform in locations:
        for directory in ["Frameworks", "PrivateFrameworks"]:
            for record in sdk_frameworks(root / directory, platform):
                key = (record["platform"], record["install_name"])
                record["sdk"] = str(sdk)
                frameworks.setdefault(key, record)
    # Preserve loader aliases for unavailable/legacy/private frameworks too.
    alias_names = set(re.findall(r'"/(\w+)\.framework/', PROVIDER_HEADER.read_text()))
    existing = {record["framework"] for record in frameworks.values()}
    for name in sorted(alias_names - existing):
        path = f"/System/Library/Frameworks/{name}.framework/{name}"
        frameworks["unavailable", path] = {
            "framework": name, "install_name": path, "platform": "unavailable",
            "targets": [], "interfaces": [], "protocols": [], "has_headers": False,
            "private": False,
        }
    names = sorted({record["install_name"] for record in frameworks.values()})
    mappings = provider_names(names)
    supplied = {
        record["framework"] for record in frameworks.values()
        if "Perry" + mappings[record["install_name"]] in products
    }
    rows = []
    for record in frameworks.values():
        product = "Perry" + mappings[record["install_name"]]
        if record["framework"] not in supplied:
            continue
        if product not in products:
            product = None
        if record["private"] or not record["has_headers"]:
            scope = "undocumented, legacy or headerless"
        elif record["interfaces"] or record["protocols"]:
            scope = "Objective-C"
        elif record["framework"] in {"Cocoa", "Quartz", "ApplicationServices", "CoreServices", "Carbon"}:
            scope = "umbrella"
        else:
            scope = "C or Swift"
        rows.append({**record, "provider_product": product, "provider_targets": products.get(product, []), "scope": scope})
    return sorted(rows, key=lambda row: (row["framework"], row["platform"], row["install_name"]))


def markdown(rows):
    lines = [
        "# Framework install-name inventory",
        "",
        "Generated from the installed SDKs and the loader's provider-name function.",
        "Interface and protocol counts identify Objective-C framework candidates.",
        "ABI declaration and export counts come from the target-specific SDKScan reports.",
        "",
        "| Framework | Platform | Provider product | Objective-C interfaces | Protocols | Scope |",
        "| --- | --- | --- | ---: | ---: | --- |",
    ]
    for row in rows:
        lines.append(f"| {row['framework']} | {row['platform']} | {row['provider_product'] or 'No provider'} | "
                     f"{len(row['interfaces'])} | {len(row['protocols'])} | {row['scope']} |")
    return "\n".join(lines) + "\n"


def scan_manifests(rows, scanner, output, include_swift, workers):
    output.mkdir(parents=True, exist_ok=True)
    tasks = {}
    for row in rows:
        if row["scope"] != "Objective-C":
            continue
        platform = row["platform"]
        for arch in ["arm64", "x86_64"]:
            if not any(target.startswith(arch + "-") or arch == "arm64" and target.startswith("arm64e-")
                       for target in row["targets"]):
                continue
            system = {"macos": "macos15.0", "ios": "ios18.0",
                      "ios-simulator": "ios18.0-simulator", "maccatalyst": "ios18.0-macabi"}[platform]
            triple = arch + "-apple-" + system
            tasks.setdefault((row["framework"], triple), row)

    def scan(task):
        (framework, target), row = task
        directory = output / target
        arguments = [str(scanner), "scan", "--sdk", row["sdk"], "--framework", framework,
                     "--target", target, "--out", str(directory)]
        # The scanner locates the appropriate Catalyst framework. A nested
        # subframework may instead need its actual directory.
        if not row["directory"].endswith("/System/Library/Frameworks/" + framework + ".framework"):
            arguments += ["--framework-directory", row["directory"]]
        if not include_swift:
            arguments.append("--no-swift")
        result = subprocess.run(arguments, text=True, capture_output=True)
        manifest = directory / (framework + ".json")
        record = {"framework": framework, "target": target, "success": result.returncode == 0}
        if result.returncode == 0:
            contents = json.loads(manifest.read_text())
            record.update({"declarations": len(contents["declarations"]),
                           "swiftDeclarations": len(contents["swiftDeclarations"]),
                           "skippedHeaders": contents["skippedHeaders"]})
        else:
            record["error"] = result.stderr[-2000:]
        return record

    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as executor:
        for result in executor.map(scan, sorted(tasks.items())):
            results.append(result)
            print(f"{result['framework']} {result['target']}: "
                  + (str(result['declarations']) + " declarations" if result["success"] else "scan failed"),
                  flush=True)
    (output / "scan-status.json").write_text(json.dumps(results, indent=2, sort_keys=True) + "\n")
    missing = [r for r in results if not r["success"] or r.get("skippedHeaders")]
    print(f"{len(results) - len(missing)}/{len(results)} framework/target scans completed without skipped headers", flush=True)
    return 1 if missing else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=pathlib.Path, default=PERRY / ".build/provider-inventory")
    parser.add_argument("--scanner", type=pathlib.Path, help="also generate declaration manifests using sdk-scan")
    parser.add_argument("--include-swift", action="store_true", help="include Swift symbol graphs in the manifests")
    parser.add_argument("--workers", type=int, default=4)
    args = parser.parse_args()
    rows = inventory(product_targets())
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "frameworks.json").write_text(json.dumps(rows, indent=2, sort_keys=True) + "\n")
    (args.out / "frameworks.md").write_text(markdown(rows))
    in_scope = {row["framework"] for row in rows if row["scope"] == "Objective-C"}
    print(f"{len(rows)} framework/platform/install-name rows, {len(in_scope)} Objective-C framework identities", flush=True)
    if args.scanner:
        raise SystemExit(scan_manifests(rows, args.scanner.resolve(), args.out / "sdk-manifests",
                                       args.include_swift, max(1, args.workers)))


if __name__ == "__main__":
    main()
