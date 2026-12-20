# Framework inventory and ABI coverage

Run the inventory on a Mac with Xcode to join the installed SDKs with the
loader's actual provider mapping:

```sh
Scripts/sdk-scan/inventory.py
```

The generated files in `.build/provider-inventory` list framework names,
install names, platform/architecture availability, provider products and
targets, and the Objective-C declaration counts used for initial scope.
Review C-oriented and umbrella rows for dependencies and for SDK framework
identities that re-export other frameworks.

Build the scanner and generate target-specific declaration manifests:

```sh
swift build -c release --package-path Scripts/sdk-scan
Scripts/sdk-scan/inventory.py --scanner Scripts/sdk-scan/.build/release/sdk-scan
```

Add `--include-swift` when the framework's Swift API is part of the audit.
The scan status file records unsuccessful scans and skipped headers.
SDK contents are generated locally and should not be committed.

For an individual built framework, scan the reference and replacement with
the same framework name, SDK and target. Supply the replacement bundle via
`--framework-directory`. Run the exported symbol comparison using the output
of `nm -gU` for the selected architecture:

```sh
sdk-scan coverage reference.json candidate.json --symbols replacement.nm \
    --out coverage.json
```

A failing comparison returns a nonzero status. The report records declared
methods, properties and types, their signatures and availability, and the
export names associated with the documented declarations. Other exports are
recorded for classification and review. They can contain undocumented names
and symbols requiring additional Swift declaration matching.

Complete coverage also requires target-specific layout and method encoding
checks, compilable import clients, and runtime behavior tests. A declaration
count or an export name alone does not establish ABI compatibility.
