---
name: "Metal Renderer (Migrating OpenGL Code to Metal)"
bundle_id: "com.example.apple-samplecode.MetalRenderer"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - date: 2026-12-16
    perry: "167ffd47"
    platform: macos
    cpu: arm64
    app_version: "1.0"
    hardware: Lenovo Duet 3
    os: Debian sid
    graphics: Metal
    env:
      - "FD_DEV_FEATURES=storage_16bit=1:storage_8bit=1"
    level: 4
    source: maintainer
    notes: >-
      Opens its window under GNOME on Wayland and draws the animated temple scene with its reflection on the Adreno 618.
      The GPU needs FD_DEV_FEATURES to meet metal2vulkan's feature floor.
      Only rendering was tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/9bfc5dd1-9d09-49d2-8d25-eb861783eb0d
        caption: The temple scene on the Adreno 618
---

This is the macOS Metal app of Apple's sample code
[Migrating OpenGL code to Metal](https://developer.apple.com/documentation/metal/migrating-opengl-code-to-metal),
built from source for arm64 with Xcode 27.3.

Turnip leaves `storageBuffer8BitAccess` and `storageBuffer16BitAccess` off for
the Adreno 618, and metal2vulkan's runtime requires both, so it refuses the GPU.
Mesa's `FD_DEV_FEATURES` turns them on. With it, 977 of 984 of the runtime's
device tests pass on this GPU: six dma-buf import tests and one null texture
descriptor test fail.

The run used metal2vulkan at `95966f2a` and Mesa 26.2.6.

[Video of the app running](https://github.com/user-attachments/assets/e86b9bd2-fd74-409c-9080-ee25f22a2592)
