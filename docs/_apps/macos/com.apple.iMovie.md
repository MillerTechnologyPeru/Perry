---
name: iMovie HD
bundle_id: "com.apple.iMovie"
platform: macos
kind: app
developer: Apple
tags: [ObjC, C++]
reports:
  - pr: 701
    date: 2026-12-14
    perry: "de667bf5"
    platform: macos
    cpu: i386
    app_version: "6.0.3"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Creates a DV-NTSC project and reopens it with a renamed 89-frame DV clip on the timeline and its source media intact. The preview pane stays blank during playback.
---

The test used the local changes from PR #701 on the recorded Perry base
before rebasing onto master. iMovie HD and its original QTKit runtime
ran offline under Xvfb with normal Perry error handling. After accepting
iMovie's graphics compatibility warning, the editor opened.

File → Import added a synthetic DV clip to the Clips shelf with a
thumbnail. Clip Info renamed it to **Perry Cut**, and dragging moved it
onto the timeline. Save Project preserved the name, timeline placement,
and all 89 frames after restarting Perry. The copy in the project's
Media folder matched the input's SHA-256 hash.

The preview pane stayed blank in the playback check. Movie export,
multi-clip editing, and PowerPC remain unverified.

![Reopened iMovie timeline with Perry Cut on the first track](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/95a175696d9abeafee80e1fbb400097d959471ae/pr-701/imovie-hd-i386-reopened-timeline.png)
