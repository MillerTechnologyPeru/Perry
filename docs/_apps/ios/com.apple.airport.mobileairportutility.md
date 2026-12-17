---
name: AirPort Utility
bundle_id: "com.apple.airport.mobileairportutility"
platform: ios
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 807
    date: 2026-12-17
    perry: "813b1772"
    platform: ios
    cpu: arm64
    app_version: "1.3.6"
    hardware: OnePlus 6T
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
    level: 2
    source: body
    notes: >-
      Draws its main screen, with the Internet globe and the search for base
      stations, and keeps running. It finds no base stations, as MobileWiFi
      and the network's details are missing, and its title is black on a dark
      bar.
    screenshots:
      - url: https://github.com/user-attachments/assets/4a5cce70-e824-4f1d-b8b8-dc6b9cc1f83c
        caption: Main screen, searching for base stations
  - pr: 808
    date: 2026-12-17
    perry: "0e933eaa"
    platform: ios
    cpu: arm64
    app_version: "1.3.6"
    hardware: OnePlus 6T
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
    level: 3
    source: body
    notes: >-
      Finds an AirPort Time Capsule on the network and draws it under the
      Internet globe with a green light. Its title is still black on a dark
      bar. The device's details and signing in were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/3a047838-f7c1-4f5a-8177-bcde03b9adc2
        caption: The AirPort Time Capsule found, its name removed from the picture
---

Finding base stations needs Avahi running, and a firewall that lets in UDP
port 5353.
