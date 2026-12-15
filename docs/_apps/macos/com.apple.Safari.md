---
name: Safari
bundle_id: "com.apple.Safari"
platform: macos
kind: app
developer: Apple
tags: [ObjC, C++]
reports:
  - pr: 709
    date: 2026-12-15
    perry: "9539eef9"
    platform: macos
    cpu: i386
    app_version: "4.0.2"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: Loads websites, accepts edited addresses and follows redirects. Requires matching Leopard framework files. Quitting can crash.
---

Safari 4.0.2 (build 5530.19) from Mac OS X 10.5.8 ran under Xvfb using
the i386 slice. The test used matching Leopard WebKit and JavaScriptCore
files alongside Perry’s WPE WebKit renderer. The web process sandbox
was enabled. The fresh profile used Apple’s homepage with RSS syndication
disabled because the Leopard PubSub agent was unavailable.

## Browsing

1. Launch Safari and wait for Apple’s homepage. The address field displays
   `https://www.apple.com/` and the loading indicator clears.
2. Press Command-L, type `https://example.orx`, press Backspace, type
   `g`, and press Return. Example Domain loads at `https://example.org/`.
3. Click **Learn more**. Safari follows the redirect to IANA’s **Example
   Domains** page. The address field shows the final URL and the reload
   button returns.
4. In a fresh profile, enter `example.org` without a scheme. Safari opens
   `http://example.org/` and displays the page.

An earlier run also displayed Google results after editing and submitting
a query in the toolbar search field.

## Limitations

The navigation tests ran with normal error handling on the Safari changes
based on `2b8c9ec3`, before rebasing onto `45cae755`. The first composited
frame after a load commits supplies both legacy layout notifications.
Quitting can raise an exception for `+[WebView canCloseAllWebViews]`.
PowerPC and RSS were not tested.

![Safari showing the IANA Example Domains page and its final address](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/f63f5eba3e8706afe66b9eada092ecfa02bc74de/pr-709/safari-4-i386-iana.png)
