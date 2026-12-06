---
name: OmniGraffle
bundle_id: "com.omnigroup.OmniGraffle"
platform: macos
kind: app
developer: The Omni Group
tags: [ObjC]
reports:
  - pr: 550
    date: 2026-12-05
    perry: "7029c0b9"
    platform: macos
    cpu: i386
    app_version: "4.2"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1920x1080"
    graphics: OpenGL ES 2
    level: 4
    source: body
    notes: The Welcome document renders upright, and a new diagram accepts a rectangle that stays selected after mouse release. The Welcome text uses Perry's simplified RTF styling.
---

Tested the i386 slice with `perry32` in a fresh offline container using
Xvfb and SDL's OpenGL ES 2 renderer. The session used OmniGraffle's
**Use Unlicensed** mode. PowerPC remains pending for a separate iBook test.

[Welcome document](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/69010a831cee5865eb8fac44e8f6d120dad7b707/Screenshots/omnigraffle-i386/welcome.png) · [Edited diagram](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/69010a831cee5865eb8fac44e8f6d120dad7b707/Screenshots/omnigraffle-i386/edited-diagram.png)
