---
name: The Unarchiver
bundle_id: "com.macpaw.site.theunarchiver"
platform: macos
kind: app
developer: MacPaw
tags: [ObjC, Swift]
reports:
  - pr: 930
    date: 2026-12-29
    perry: "6804019d"
    platform: macos
    cpu: x86_64
    app_version: "4.3.9"
    hardware: AMD EPYC 9V74 virtual machine
    os: Debian 13
    resolution: "1280x900"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
    level: 4
    source: body
    notes: The Unarchiver extracts ZIP, password-protected ZIP, GNU tar.gz, 7z and RAR archives. A PAX tar.gz sample loses an accented character in a filename, and Finder does not open after extraction.
    screenshots:
      - url: https://github.com/user-attachments/assets/e0a5e430-c395-4f62-a1d4-c49509ece190
        caption: Archive Formats in Preferences
---

The site build (147) shows its preferences and prompts for passwords and
filename encodings. After accepting the terms on first launch, reopen the
archive to extract it. A pending analytics request can delay quitting.
The test blocks outbound HTTP writes to avoid that delay.

The extracted files match the originals, including nested binary data
and empty files. The RAR sample also preserves a symbolic link and an
empty directory. In the PAX sample, `café.txt` becomes `caf?.txt`.
