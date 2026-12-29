---
name: Doxygen
bundle_id: "nl.doxygen.Doxygen"
platform: macos
kind: app
developer: Dimitri van Heesch
tags: [C++]
reports:
  - pr: 985
    date: 2026-12-29
    perry: "be5f86b1"
    platform: macos
    cpu: x86_64
    app_version: "1.18.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The bundled generator produces HTML and XML. Doxywizard loads a project and displays its configuration. Run starts the child but it waits for input. Stop returns to idle.
---

Both programs in the [Intel release](https://github.com/doxygen/doxygen/releases/tag/Release_1_18_0)
ran with default error handling. Opening a Doxyfile in Doxywizard
populated the project name, working directory and input and output paths.
The Run tab and Show configuration work, though drawing can be slow.
GUI generation did not finish.

For generation, run `Contents/Resources/doxygen` with the Doxyfile path
or pipe the configuration to the generator with `-b -`. Both runs
produced HTML and XML for a sample header. The output contained the
documented function, its two parameters and the return description.
