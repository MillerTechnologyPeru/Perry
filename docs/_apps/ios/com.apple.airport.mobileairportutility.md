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
      and the network's details are missing. Its title is black on a dark bar,
      as it is on an iPhone.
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
      Internet globe with a green light, as on an iPhone. The device's details
      and signing in were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/3a047838-f7c1-4f5a-8177-bcde03b9adc2
        caption: The AirPort Time Capsule found, its name removed from the picture
  - pr: 813
    date: 2026-12-17
    perry: "3e262662"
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
      The topology is an iPhone's: the Internet and the AirPort Time Capsule
      with their pictures, the line between them and green lights, centered
      again when the display is turned. The device's details were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/98ab9d69-05cb-4001-9a0a-55efbd6c2ea9
        caption: The topology, the base station's name removed from the picture
  - pr: 816
    date: 2026-12-17
    perry: "eb88a308"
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
      Everything that works before signing in does: the Internet's details,
      the base station's network and hardware information, the same as on an
      iPhone, and the password prompt. Signing in was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/484d427d-2bba-498d-9593-19386390d465
        caption: The Internet's details
      - url: https://github.com/user-attachments/assets/f31b2730-d3e7-47fb-8532-434989cb777a
        caption: The password prompt, the names removed from the picture
  - pr: 819
    date: 2026-12-17
    perry: "6864b975"
    platform: ios
    cpu: arm64
    app_version: "1.3.6"
    hardware: OnePlus 6T
    os: Debian 13
    level: 3
    source: body
    notes: >-
      Runs without PERRY_UNIMPLEMENTED, as Perry now has MobileWiFi. The Wi-Fi
      Scan screen, off until EnableWiFiSurvey is set, lists the networks around
      the phone. Joining a network is refused. The base station is found in
      each of five launches, and shown dimmed with a warning while the phone's
      Avahi doesn't answer. Signing in was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/4b6a68d9-1e5b-419d-ae84-72aeb9999bd9
        caption: The topology with the base station found, its name removed
      - url: https://github.com/user-attachments/assets/30fb5951-95ef-4c7a-b62d-a6758fe144ce
        caption: The networks around the phone, their names and addresses removed
      - url: https://github.com/user-attachments/assets/e0bc917a-1bc7-42a3-abfa-1c652ebc4af0
        caption: The base station while it can't be reached, its name removed
      - url: https://github.com/user-attachments/assets/5ae008fa-1221-4404-965c-a6ecd6eab19a
        caption: The Internet's details
  - pr: 843
    date: 2026-12-17
    perry: "bd1eed72"
    platform: ios
    cpu: arm64
    app_version: "1.3.6"
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    notes: >-
      Signs in to an AirPort Time Capsule (firmware 7.8.1), with the password
      typed by its owner and then saved, and shows its address, version,
      network and wireless clients. Edit lists Base Station, Network, Guest
      Network and Internet Connection, and each opens; their values match
      AirPort Utility for Mac's on the same device. Only Cancel and Back were
      used: no setting was saved. Not checked: the editor's top-right button,
      which reads Edit, against an iPhone.
    screenshots:
      - url: https://github.com/user-attachments/assets/0ffa8bcb-df64-4237-bfa8-2b9ce63ac7e0
        caption: The settings editor, its name removed
      - url: https://github.com/user-attachments/assets/aa58d1ff-4185-42ff-a693-a0014334b766
        caption: The Internet connection's settings
  - pr: 850
    date: 2026-12-18
    perry: "c4aba2d0"
    platform: ios
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    app_version: "1.3.6"
    notes: >-
      Keeps running through Wi-Fi turned off and on and the tablet sleeping
      and waking, and shows the AirPort Time Capsule again afterwards without
      a restart, and recovers when its window is minimized and restored. Ten
      launches in a row each found it, with no crash, and it
      ran for 30 minutes with no crash.
    screenshots:
      - url: https://github.com/user-attachments/assets/96777cfd-51bf-43de-9dfd-b8edce2a0f0e
        caption: The topology after a launch, the base station's name removed
      - url: https://github.com/user-attachments/assets/84f34a16-8a63-494a-920e-b54b8b48a737
        caption: The base station after returning from the background, names removed
      - url: https://github.com/user-attachments/assets/de0c4b70-7f64-4d08-bd93-a14f5c41c5c2
        caption: Its network
      - url: https://github.com/user-attachments/assets/d9952775-d1d9-4eb8-ad7b-3ceab49b30c0
        caption: Its hardware, the serial number and addresses removed
      - url: https://github.com/user-attachments/assets/4b088525-279d-4eab-88f6-0bcac35f758a
        caption: Its Internet connection
---

Finding base stations needs Avahi running, and a firewall that lets in UDP
port 5353.
