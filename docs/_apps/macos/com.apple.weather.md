---
name: Weather
bundle_id: "com.apple.weather"
platform: macos
kind: app
developer: Apple
tags: [Swift, ObjC]
reports:
  - pr: 865
    date: 2026-12-20
    perry: "b673d186"
    platform: macos
    cpu: x86_64
    app_version: "6.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "PERRY_UIKIT_SCREEN=1024x768"
      - "PERRY_UIKIT_DISPLAY_SCALE=1"
    level: 3
    source: body
    notes: >-
      Weather 6.0 (1318) from macOS Tahoe 26.7.4 launches as a Mac Catalyst
      app with the matching private frameworks supplied locally. A diagnostic
      cache writer fetched current conditions and forecasts from Open-Meteo
      and stored them using native WeatherDaemon's cache API. WeatherKit
      retrieved the current conditions, 273 hourly entries, and 11 daily
      forecasts for the Clemson test location. Weather reported a successful
      data update and removed its offline banner. The UIKit snapshot showed
      the local time, South Carolina, Clear, and a temperature of -3 degrees
      Celsius, consistent with the freshly fetched -3.1 degree measurement.
      CoreLocation authorization for a simulated test coordinate persists
      across launches, and CoreRoutine completes learned-location requests
      with an empty result. The detailed forecast pane remains blank. A separate
      SwiftUI split-view fixture reproduced the selection binding failing to
      update even when UIKit delivered the corresponding selection delegate call.
      Opening the application menu reached an inherited UIKit responder method
      that was missing. The subsequent responder fix has been built, but menu
      navigation and detailed forecast rendering have yet to be verified.
      Tested with incrementally rebuilt providers and a diagnostic Swift
      runtime overlay.
    screenshots:
      - url: https://github.com/user-attachments/assets/9df3fb95-438e-4f9e-8c40-be0f1af7e064
        caption: Weather displays current conditions and temperature in the saved location sidebar
---
