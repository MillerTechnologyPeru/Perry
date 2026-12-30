---
name: Graphviz
executable: "dot"
platform: macos
kind: tool
developer: Graphviz Authors
reports:
  - pr: 1212
    date: 2026-12-30
    perry: "a74cb604"
    platform: macos
    cpu: x86_64
    app_version: "16.1.2"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "GVBINDIR=<prefix>/lib/dot-plugins"
    level: 4
    source: body
    notes: The dot layout with Quartz text and raster output rendered PNG, JPEG, SVG and PDF. The default plugin configuration requires additional Pango and Cairo libraries.
---

Extract the conda-forge Intel Mac packages
[graphviz 16.1.2](https://conda.anaconda.org/conda-forge/osx-64/graphviz-16.1.2-h85c833c_0.conda)
and [libltdl 2.4.3a](https://conda.anaconda.org/conda-forge/osx-64/libltdl-2.4.3a-h6e061ac_1.conda)
into a fresh directory. Set `prefix` to its absolute path.
The packaged configuration selects Pango, which needs additional
dependencies. Build a separate plugin cache for Quartz.

```sh
export GVBINDIR="$prefix/lib/dot-plugins"
mkdir -p "$GVBINDIR"
for plugin in core dot_layout quartz; do
    ln -s "../graphviz/libgvplugin_${plugin}.8.dylib" "$GVBINDIR/"
done
perry "$prefix/bin/dot" -c
echo 'digraph { Draft -> Review -> Publish; Review -> Revise -> Draft }' > sample.dot
perry "$prefix/bin/dot" -Tpng sample.dot -o sample.png
```

PNG output previously aborted at CGImageDestinationCreateWithDataConsumer.
A styled graph now renders as a 469 × 196 PNG and JPEG. The SVG contains
all four nodes and four edges. Text extracted from the PDF includes all
four node labels and both edge labels. Other layout engines and the full
plugin set remain untested.
