---
name: AirPort Utility
bundle_id: "com.apple.airport.airportutility"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 795
    date: 2026-12-16
    perry: "cb709122"
    platform: macos
    cpu: x86_64
    app_version: "6.3.9"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1920x1200"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: >-
      AirPort Utility opens from a fresh profile and automatically discovers a
      fourth-generation AirPort Time Capsule running firmware 7.8.1. The
      topology shows the base station with a green status indicator, and the
      device details popover and configuration workflows remain unverified.
    screenshots:
      - url: https://github.com/user-attachments/assets/e81d0044-fa02-4b96-b959-b0c9801e063d
        caption: AirPort Utility showing the discovered AirPort Time Capsule
  - pr: 807
    date: 2026-12-17
    perry: "813b1772"
    platform: macos
    cpu: arm64
    app_version: "6.3.9"
    hardware: OnePlus 6T
    os: Debian 13
    level: 3
    source: body
    notes: >-
      Opens, keeps its settings between launches and finds an AirPort Time
      Capsule over Bonjour. The pictures of the Internet and the base station
      are missing from the topology, and the line between them is off to one
      side. The device details and configuration were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/5c934b1a-79e8-45f0-a4aa-585f38dca190
        caption: The AirPort Time Capsule found, its name removed from the picture
  - pr: 813
    date: 2026-12-17
    perry: "3e262662"
    platform: macos
    cpu: arm64
    app_version: "6.3.9"
    hardware: OnePlus 6T
    os: Debian 13
    level: 3
    source: body
    notes: >-
      The topology is the one macOS draws: the Internet above, the AirPort
      Time Capsule below, with their pictures, the line between them and green
      lights, centered again when the window's size changes. The device details
      and configuration were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/b6098cce-0686-4de5-ba4f-630545e9f439
        caption: The topology, the base station's name removed from the picture
      - url: https://github.com/user-attachments/assets/7b858b06-389f-493b-b74f-dde55832b894
        caption: The same with the display turned
  - pr: 816
    date: 2026-12-17
    perry: "eb88a308"
    platform: macos
    cpu: arm64
    app_version: "6.3.9"
    hardware: OnePlus 6T
    os: Debian 13
    level: 3
    source: body
    notes: >-
      Everything that works before signing in does: the Internet's details,
      the base station's Enter Password prompt, Other Wi-Fi Devices, Settings,
      About and the menus, on and off as on a Mac. AirPort Utility Help is off,
      as there is no Help Viewer. Signing in and configuration were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/c990d0c0-50cb-46ce-9f97-55c15376024d
        caption: The Internet's details
      - url: https://github.com/user-attachments/assets/59e03cc3-7a8b-4ce8-876c-e8f151828d77
        caption: The Base Station menu with nothing selected, the base station's name removed
      - url: https://github.com/user-attachments/assets/4d5eef98-47bf-4e42-8351-8cfe5c2a161f
        caption: Settings
  - pr: 819
    date: 2026-12-17
    perry: "6864b975"
    platform: macos
    cpu: arm64
    app_version: "6.3.9"
    hardware: OnePlus 6T
    os: Debian 13
    level: 3
    source: body
    notes: >-
      As in the report before, with CoreWLAN on the NetworkManager client it
      now shares with MobileWiFi: the Internet's details and Settings were
      looked at again. It finds the base station and asks for its password.
      Signing in and configuration were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/99903423-95b5-4be1-85bb-2d884561b80f
        caption: The topology with the base station found, its name removed
      - url: https://github.com/user-attachments/assets/22c6cbf6-6cc7-4552-b979-3dc8f935e389
        caption: The Internet's details
      - url: https://github.com/user-attachments/assets/6b51a320-0997-4e7a-9784-a706a3a41783
        caption: Settings
  - pr: 838
    date: 2026-12-17
    perry: "92853c19"
    platform: macos
    cpu: arm64
    app_version: "6.3.9"
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    notes: >-
      Signs in to an AirPort Time Capsule, keeps its password in the keychain
      and shows the network, addresses, serial number, version and clients.
      What it shows after a wrong password was not tried. The settings were
      not opened.
    screenshots:
      - url: https://github.com/user-attachments/assets/a32afe98-5a12-46b8-85a6-49baf476b2c6
        caption: The base station after signing in, its names, serial number and clients removed
  - pr: 839
    date: 2026-12-17
    perry: "3ac15011"
    platform: macos
    cpu: arm64
    app_version: "6.3.9"
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    notes: >-
      Opens all of an AirPort Time Capsule's settings: Base Station, Internet,
      Wireless, Network and Disks, and their option sheets, with the same
      values as on a Mac. The option sheets' titles are cut short. Saving
      settings was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/a343cf10-8089-48c4-bdc6-951aabe47dec
        caption: The base station, its names, serial number and clients removed
      - url: https://github.com/user-attachments/assets/d6932d44-dc8a-4cf6-895c-8ecdd175b7ad
        caption: Network settings
      - url: https://github.com/user-attachments/assets/3decdd69-dc05-41d2-b378-4f6ce21267c9
        caption: Disks settings
  - pr: 850
    date: 2026-12-18
    perry: "c4aba2d0"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    app_version: "6.3.9"
    notes: >-
      Ten launches in a row each found the AirPort Time Capsule, with no
      crash, and it ran for 30 minutes still showing it. With Wi-Fi turned off
      it dims the base station with a warning, and shows it again once Wi-Fi
      is back, without a restart. Sleep was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/abcaf491-fe09-4d17-914e-28a3d5dd8877
        caption: The topology after 30 minutes, the base station's name removed
      - url: https://github.com/user-attachments/assets/695b2e1f-19b7-4bff-94ec-31bc980226fd
        caption: Wi-Fi off, the base station dimmed with a warning, its name removed
      - url: https://github.com/user-attachments/assets/95c663e0-5b10-48f8-b525-ac399cda4e7f
        caption: Wi-Fi back on, its name removed
---

The arm64 report ran the app's arm64e slice converted to arm64, as Perry runs
only arm64. Finding base stations needs Avahi running, and a firewall that lets
in UDP port 5353.
