---
name: Journey
executable: "AP-Journey"
platform: ios
kind: tool
reports:
  - date: 2026-12-17
    perry: "2f020fb6"
    platform: ios
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    graphics: Metal
    env:
      - "PERRY_METAL_PREPARE=headless"
    level: 2
    source: maintainer
    notes: Draws its first screens and runs for as long as it was left, though it crashes in its slideshow in most launches.
---
[Journey on the App Store](https://apps.apple.com/us/app/journey/id1445593893). Its bundle identifier is `AP-Journey`, which is not reverse-DNS, so the page is listed by executable name.

Launch times on the Duet 3, from the start of `perry` to the first frame, for
the shader preparation in [Documentation/Plans/metal-shader-precompile.md](https://github.com/MillerTechnologyPeru/Perry/blob/master/Documentation/Plans/metal-shader-precompile.md):

| Launch | First frame | Pipelines the app made |
| --- | --- | --- |
| Cold, nothing prepared | 4.4 to 4.7 s | 107 to 191 in 0.6 to 1.0 s |
| Warm, cache there | 3.0 to 3.1 s | 86 in 75 ms |
| New metal2vulkan, prepared (helper 1.9 s) | 6.1 to 6.2 s | 62 in 49 ms |

Preparing moves the pipeline work before the app starts and costs about 1.6 s
more to the first frame than not preparing, so `PERRY_METAL_PREPARE=0` starts it faster.
