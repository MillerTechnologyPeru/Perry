---
name: Mach-O Browser
bundle_id: "net.synchroma.Mach-O-Browser"
platform: macos
kind: app
developer: David Schweinsberg
tags: [ObjC]
reports:
  - pr: 1347
    date: 2027-01-01
    perry: "537dcb35"
    platform: macos
    cpu: x86_64
    app_version: "0.9"
    hardware: HP Notebook
    os: Debian 12
    level: 4
    source: body
    notes: Opens Mach-O files and shows their load commands, segments, symbols and hex dump. Switching architectures and the About panel work. The File > Open panel appears, but no file was opened through it.
---

Release 0.9.4 from the
[project's GitHub page](https://github.com/dcsch/macho-browser/releases/tag/v0.9.4)
ran with no environment flags beyond tracing and scripted clicks.

It was tested on its own executable, with the values compared with `otool`
and `nm` on a Mac. All 21 load commands are listed. The `__DATA` segment's
offset, size and 17 sections match, as do the symbol table's 101 symbols, a
library's name and versions, and the code signature's offset and size.

A program built for x86_64 and arm64 opens on its x86_64 half. Choosing arm64
in the toolbar's Architecture pop-up lists that half's 16 load commands.
Commands newer than the app are greyed out.
