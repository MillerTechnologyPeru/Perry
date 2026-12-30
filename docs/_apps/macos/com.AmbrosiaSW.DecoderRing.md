---
name: Decoder Ring
bundle_id: "com.AmbrosiaSW.DecoderRing"
platform: macos
kind: app
developer: Ambrosia Software
reports:
  - pr: 1163
    date: 2026-12-30
    perry: "9613ef66"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: The product menu, checkbox and name field work. The license code field and Decode action were not tested.
---

### Intel Mac form controls

I ran the x86_64 slice of [Decoder Ring 1.0.0](https://macintoshgarden.org/games/decoder-ring)
offline with an empty home directory. [Darling's report](https://appdb.darlinghq.org/software/DecoderRing)
stops while loading the bundled ASWAppKit framework because NSFocusStack
is missing. Perry also warned about that class, then displayed the main
form with the Ambrosia artwork and a 52-item product menu.

End scrolled to WireTap Anywhere 2 and Return selected it. I reopened
the menu and pressed Home, Down and Return to choose Apeiron. I checked
Movable, entered Sample Name, selected it with Command-A and cleared
it with Backspace. Command-Q exited with status zero. I did not enter
a license code or submit the form.

To repeat the UI checks at 1× scale, run the following command with
bubblewrap, xdotool, ImageMagick and Tesseract installed.

```sh
xvfb-run -a -s "-screen 0 1280x800x24" Scripts/test-decoder-ring.sh \
  .build/debug/perry /path/to/DecoderRing.app /tmp/decoder-shots
```
