---
name: StudyAtrium
bundle_id: "app.studylife.mobile"
platform: maccatalyst
kind: app
tags: [Mono]
reports:
  - pr: 1155
    date: 2026-12-30
    perry: "2d0dfb11"
    platform: maccatalyst
    cpu: x86_64
    app_version: "1.30.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_UIKIT_WEB_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "LP_NUM_THREADS=2"
    level: 2
    source: body
    notes: Three startup failures are fixed. The Intel Mac build now renders the self-hosted server setup page offline. No connection or sign-in tested.
  - pr: 1157
    date: 2026-12-30
    perry: "78852c76"
    platform: maccatalyst
    cpu: x86_64
    app_version: "1.30.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_UIKIT_WEB_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_BITMAP_RENDERER=cairo"
    level: 2
    source: body
    notes: Command-A selects the server URL and Backspace clears it. Rapid typing still loses characters. Tested offline without connecting.
---

### Intel Mac Catalyst startup

I ran the x86_64 slice of the [Mac release](https://github.com/lukislp/studyatrium-app/releases/tag/v1.30.1)
(build 13001, executable StudyLife.App) with an isolated home directory
and no network. The [Darling report](https://appdb.darlinghq.org/software/StudyAtrium)
lists the same version.

The original launch crashed in SystemNative_iOSSupportVersion. Returning
the support version through NSDictionary let .NET reach scene creation.
An empty set of user activities then exposed a missing mutation counter.
After that fix, the app reached its Blazor web view configuration and
tried to set the scroll view's content inset adjustment behavior.
WKWebView now retains a scroll view for those settings. WPE still handles
the page itself. The under-page color is stored but not rendered separately.

With WPE WebKit and xdg-dbus-proxy available, the window initially
showed a solid background. The setup page appeared within the 55-second
test. It explained how to set up a server and displayed the Server URL
field, Connect button and policy links. Fontconfig reported a missing
default configuration, but the form text was readable.

The executable still had 26 unresolved imports in GSS, Security and
libSystem with the Intel Swift runtime installed. I did not press
Connect, sign in or test study materials.

On a second offline launch, I focused the Server URL field and typed
`https://example.invalid`. The field still showed its placeholder after
five seconds. I tried Command-A and Backspace. Later captures showed
partial text including `htps`. I could not verify correct input or clearing.


### Selecting and clearing the server URL

I repeated the offline test using Cairo. With an 850 ms xdotool typing
delay, the field displayed `https://example.invalid`. Before the fix,
Command-A appended an extra `a`. Backspace then removed only that letter.

With the keyboard changes, another 850 ms run dropped characters
even though the trace logged all 23 text events. Command-A highlighted
all the displayed text without inserting another letter.
Backspace restored the placeholder. In a second test, Ctrl-A selected
`example`, Backspace cleared it, and typing `abc` worked afterward.
At an 1800 ms typing delay I verified the complete URL, highlighted
selection and restored placeholder in sequence.

One launch with a custom temporary directory showed a Blazor error
on the loading screen. Retrying with the default temporary directory
reached the form. At a 130 ms typing delay before the fix, I saw
`htps://xmle.invld`. Reliable fast input and server access remain unverified.
