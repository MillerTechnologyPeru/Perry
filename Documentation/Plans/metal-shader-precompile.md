# Preparing Metal shaders before an app starts

Status: phase 1 measured, and it says that making a pipeline is cheap and a
cache that has it saves little (see "Phase 1: measured"); the phases are built
anyway, one pull request each, and the last one reports what they save. Phase 2
to 5 are done (see "Phase 2: the helper", "Phase 3: the loader and the window", "Phase 4: the manifest" and "Phase 5: measured"). Test game: Oceanhorn: Chronos Dungeon (iOS, decrypted copy supplied
by the tester; never stored in the repository).

## Goal

On the first launch of an app that uses Metal, translate as much of its shader
work to Vulkan as can be known ahead, show a window that says so, and only then
start the app. Later launches start at once unless something that matters
changed.

## What can be known ahead

metal2vulkan lowers one function at a time, and the lowering depends on how a
pipeline uses it (`LoweringInputs`: vertex fetch, attachment formats,
multisampling, storage image formats and so on).

| Work | Known from the bundle | How it is prepared |
| --- | --- | --- |
| Compute kernels without function constants or stage input | yes | made as pipeline states |
| Kernels that need constants or a descriptor | no | replayed from the manifest |
| Render pipelines | no: formats and vertex layout are in the app's code | replayed from the manifest |
| Source passed to `newLibraryWithSource:` | no | compiled when the app passes it, and kept ([metal-source.md](../metal-source.md)) |

So the first launch of a game prepares its kernels and checks its libraries, and
render pipelines are prepared from the second launch on, or on the first when a
manifest is supplied. The window must not promise that stutter is gone.

## Design

### Where the launch waits

In `Sources/PerryLoader/main.c`, after `enter_container` and
`perry_load_executable`, and before `perry_run_initializers`. No code of the app
has run there.

Prepare when an image depends on Metal or MetalKit, or the bundle holds a
`.metallib` (some engines load their framework later), and the stamp is missing
or stale.

### A separate process

The loader starts `perry-shader-prepare` and waits for it. In the app's own
process the helper's UI and classes would be in place before the app's, and a
translator crash would take the app down. Its work survives in metal2vulkan's
on-disk cache, which it shares with the app because it inherits the container's
`HOME`.

The helper releases its device before it exits, so the pipeline cache is
written.

### The window

An alert in the style of the app's platform (`UIAlertController` for iOS,
`NSAlert` for macOS), in a window of its own:

> **Preparing graphics**
> <App> uses Apple's Metal. Perry is finding its shaders and converting them
> for this device's GPU. This happens on the first launch and after updates.
>
> Found 3 libraries, 214 functions · Converting 37 of 61
>
> [Skip]

It ends by itself. Functions that cannot be converted are counted ("4 shaders
are not supported; parts of the app may not draw"), with their names in the log.

### Discovery

Every `.metallib` under the bundle, its frameworks and resource bundles. For
each: load it, list its functions, record each function's type, and count the
libraries and functions that fail.

### The manifest

`PerryMetal` records each pipeline the app makes: library hash, function names,
function constants and the whole descriptor. It is written to
`Library/Caches/perry-shaders/` in the container, in a versioned format. The
helper replays the entries whose library hash still matches.

A manifest holds no shader code, so one recorded for an app version could later
ship with its compatibility report and give a first launch full coverage.

### When it runs again

The stamp holds the app's version, the hashes of its libraries, Perry's and
metal2vulkan's versions and the GPU's pipeline cache UUID.

### When it goes wrong

- Skip, or closing the window, starts the app. The stamp is not written.
- A helper that crashes or stalls is stopped and the app starts. The function
  being converted is noted and left out next time.
- No display, or no usable GPU: nothing is shown and the app starts.
- `PERRY_METAL_PREPARE=0` turns it off; `=force` ignores the stamp.

## Phases

1. **Measure.** Run Chronos Dungeon on the Duet 3 with `PERRY_TRACE`. Count its
   libraries, functions and pipelines, and time a cold launch against a warm
   one. If warming the cache saves little, stop here.
2. **Helper without UI.** Discovery, kernels, stamp. Fixture: `Forge`, whose
   kernels lavapipe can run in CI.
3. **Loader hook and window.** Prove first that a native Perry executable can
   show the alert by itself.
4. **Manifest.** Record, replay, and check that a second launch makes no new
   lowerings.
5. **Report** the game in `docs/_apps/ios/`, with both launch times.

## Phase 1: measured

`PERRY_METAL_TIMING=1` logs how long metal2vulkan took for each library and
pipeline, with the totals so far. Two games ran on the Duet 3 (Adreno 618),
each from a container with no metal2vulkan cache and then from the cache that
run left. Neither game got far: Journey crashed after 3 s, in its slideshow,
and Pocket Mortys stopped at 14 s on an exception from an advertising library.

| Game | Made in the run | Cold | Warm |
| --- | --- | --- | --- |
| Journey | one library of 3.4 MB | 7 ms | 6 ms |
| Journey | render pipelines, first 3 s | 62, 333 ms (5.4 ms each) | 86, 185 ms (2.2 ms each) |
| Pocket Mortys | render pipelines | 7, 48 ms | 7, 6 ms |

The slowest single pipeline took 16 ms cold. Frames that took over 100 ms
between two frames were the same cold and warm: 2 and 2 in Journey; 7 and 7 in
Pocket Mortys, the longest 1084 ms cold and 1023 ms warm. A game with a thousand
pipelines would spend about five seconds making them cold, spread through play
as it asks for them, and preparing them first would save about three.

So the cost this plan would remove is small next to the rest of a first launch,
and the hitches are not made of it. What these runs leave open: they covered
seconds, not a level of a game; and a pipeline's Vulkan compile may be left to
its first draw, where this timing does not see it. A later measurement should
run a game that stays up for minutes, such as Chronos Dungeon, before anything
below is built.

Two things the runs showed that the plan did not expect, both fixed apart from
this plan: an iOS app starts with `/` as its working directory, which Journey
needs to open its sound files, and `MTKTextureLoader` reads PVR files, which
Journey's textures are.

## Phase 2: the helper

`perry-shader-prepare [--check] [--force] <App.app>` (`Sources/PerryShaderPrepare`)
runs apart from the app, with the container's `HOME` so that metal2vulkan's
cache is the app's. It finds every `.metallib` in the bundle, opens each, lists
its functions and their types, and makes the pipeline of each compute kernel. It
says what it did a line at a time on stdout (`found`, `prepared <done> <of>
<kernel>`, `unsupported`, `unreadable`, `skipped`, then `result`), which the
window of phase 3 reads. Its exit status says: 0 done or current, 1 no Metal
device, 2 usage, 3 stale (with `--check`), 4 no Metal library.

The stamp is `Library/Caches/perry-shaders/stamp` in the container: the app's
version, the size and time of libmetal2vulkan.so and of the helper, the GPU's ids
and UUID, and each library's size and hash. A kernel is noted in `converting`
before it is made; a file left there is a crash, and the kernel goes to `skip`
and is left out from then on.

On the Duet 3, Journey (480 functions: 229 vertex, 229 fragment, 22 kernels) takes
0.6 s the first time and 0.3 s to find the stamp current. Pocket Mortys has no
library in its bundle, so there is nothing to find.

## Phase 3: the loader and the window

After `enter_container` and the change to `/`, the loader runs
`perry-shader-prepare --launch <App.app>` and waits for it, whatever becomes of
it (`PERRY_SHADER_PREPARE` names the program; beside `perry` by default;
`PERRY_METAL_PREPARE=0` skips it, `force` ignores the stamp, `headless` works with
no window). The helper looks for libraries first, which an app without any ends
at once, then for a display: with none it does nothing and the app starts.

The window is not the alert the plan described. A native Perry program has no
UIKit to make a `UIAlertController` with: that lives in providers that a Mach-O
app loads. The window is SDL3's, opened at run time, drawn with SDL's debug font:
a title, the explanation, "Found 1 library, 480 functions - Converting 22 of 22",
a bar and a Skip button. It looks like a progress dialog and not like an iOS
alert. The same text could be drawn by Perry's UIKit once a Mach-O program can be
built for it on Linux.

Skip, Escape or closing the window starts the app and writes no stamp. A step
that goes two minutes without anything changing is given up on: the helper
exits, the kernel stays in `converting`, and the next run skips it.
`PERRY_SHADER_PREPARE_SLOW=<ms>` waits that long before each kernel and
`PERRY_SHADER_PREPARE_SNAPSHOT=<file>` saves the window as a BMP, to see it.

## Phase 4: the manifest

`PerryMetal` writes each render pipeline an app makes, and each compute kernel
made with function constants, to `Library/Caches/perry-shaders/manifest` in the
container (`PERRY_METAL_MANIFEST=0` turns it off). A line holds the descriptor's
bytes, canonicalized with `perry_m2v_canonical_render_descriptor` (the padding
between its fields is not set, so two launches would otherwise write different
bytes for the same pipeline), and each function as the hash of its library's
bytes, its name and its constants: where to find a shader, and nothing of one.
Lines already there are not written again.

The helper makes the pipelines of the lines whose libraries the bundle has, after
the kernels. The manifest's size and hash are in the stamp, so a launch that
added a pipeline makes the next one stale, and the one after that finds nothing to do.
On the Duet 3, Anvil (two render pipelines): the first launch makes them in 2 ms
and 3 ms and writes the manifest; the second launch's helper makes both and the
app finds them in 0 ms; the third and fourth say nothing and write nothing.

Not covered: a library the app makes from source (`newLibraryWithSource:`), as
Pocket Mortys does, has no file for the helper to find; such an app needs its
compiled libraries supplied, as the section on Pocket Mortys says. (Since then
Perry compiles source itself: see [metal-source.md](../metal-source.md).)

## Phase 5: measured

Journey (AP-Journey, 480 functions, 22 kernels), started from `/` on the Duet 3
with its container fresh, from `perry` start to the first frame counted by
`PERRY_UIKIT_FPS`. The pipeline time is the sum `PERRY_METAL_TIMING` gave for the
render pipelines the app made, 20 s of each launch, three launches of each unless
stated. "A new metal2vulkan" is its cache and the stamp wiped, as a changed
`libmetal2vulkan.so` does.

| Launch | Helper | First frame | Pipelines made by the app |
|---|---|---|---|
| Cold, nothing prepared (`PERRY_METAL_PREPARE=0`) | none | 4.4 to 4.7 s | 107 to 191 in 0.6 to 1.0 s |
| Warm, cache there | none | 3.0 to 3.1 s | 86 in 75 ms |
| A new metal2vulkan, not prepared | none | 4.4 to 4.7 s | 107 to 187 in 0.6 to 1.0 s |
| A new metal2vulkan, prepared | 1.9 s, with the window | 6.1 to 6.2 s | 62 in 49 ms |

What this says:

- The helper moves the work and does not remove it. It makes 22 kernels and
  about 227 pipelines from the manifest in 1.9 s, and the app's own pipeline time
  falls from 0.6 to 1.0 s to 50 ms, but the first frame comes about 1.6 s *later*
  than an unprepared cold launch, because the work now comes before the app starts
  and the Vulkan pipelines are made twice (the helper's, then the app's, which the
  translation cache only answers part of).
- What it buys is the absence of in-game hitches while a pipeline is made. On
  this game the hitches were the same cold and warm (phase 1), so it buys little
  here; a game that makes its pipelines as levels load might gain more.
- A launch with a current stamp costs nothing. The 0.6 s the helper took in the
  launches after the first was a launch that had added a manifest entry.

So the plan's gate holds: on Journey the preparation costs more than it saves.
It is on by default in the loader (`PERRY_METAL_PREPARE=0` turns it off), so
whether it should stay the default is for the pull request to settle; the
measurement says to turn it off, or to run it only when asked, until a game
shows a hitch it removes.

The report is `docs/_apps/ios/AP-Journey.md`, a maintainer report at level 2 with
no screenshot. Oceanhorn, the one game with a page that we have, draws with
OpenGL ES and has no Metal library; Pocket Mortys makes its libraries from source.

## Risks and open questions

- Render pipelines are likely most of a game's shader cost, so phase 2 alone may
  change little.
- metal2vulkan caps its lowering store (128 MiB by default) and drops old
  entries; a large game may need more.
- The Adreno 618 needs `FD_DEV_FEATURES=storage_16bit=1:storage_8bit=1` before
  there is a device at all.
- The game may not reach its first frame for other reasons (App Store receipt or
  Game Center checks, missing framework symbols). Phase 1 finds that out.

## Tried so far

Neither of these uses Metal, so neither can measure phase 1. Both ran on the
Duet 3 with Perry at `167ffd47`.

| App | Graphics | Result |
| --- | --- | --- |
| Oceanhorn 3.4 (iOS, arm64; the first game, not Chronos Dungeon) | OpenGL ES | starts compositing, then crashes with a segmentation fault; GameKit leaderboard classes are missing |
| Osmos 1.8.7 (macOS, arm64) | OpenGL | reaches its full screen prompt, whose strings are missing (raw keys shown) |

Passing Osmos `-AppleLanguages "(en)"` ends in `-[NSString objectAtIndex:]`:
Perry keeps a defaults argument as a string, where Foundation reads it as a
property list.

### Pocket Mortys: what it changes

Rick and Morty: Pocket Mortys 2.41.0 (Unity, iOS, arm64) is a Metal app. Its
bundle holds no `.metallib`: it passes Metal source to
`newLibraryWithSource:options:error:` as it runs.

- The first screens asked for 15 sources over several launches. All compiled on a Mac with
  `Scripts/compile-metal-sources.sh`, and then a launch missed none.
- metal2vulkan kept vertex and fragment lowerings and render records in the
  container's cache.
- With the terms accepted it plays: story dialogue and a battle drew, past
  what the one scripted tap could reach. Scenes asked for two more sources (17 in all), and a background
  drew magenta while they were missing.

So for a Unity game like this, discovery from the bundle finds nothing, and
Linux cannot compile what the app passes. Preparing it needs the compiled
libraries supplied with the manifest (keyed as `SourceCache` keys them), or a
Metal Shading Language compiler that runs on Linux. A first launch with neither
cannot be prepared. Perry has that compiler now
([metal-source.md](../metal-source.md)): the game's sources are compiled as it
passes them, and no launch needs a Mac.

The Duet build of Perry first had to be fixed: without `PKG_CONFIG_PATH` naming
the dev root, `libPerryJavaScriptCore.so` was not linked to WebKitGTK's
JavaScriptCore.

### Journey: a library the translator refuses

Journey 1.0.3 (iOS, arm64) ships a `default.metallib`, the case the preparation
step is for. On the Duet 3 it crashed within seconds: metal2vulkan refused the
`VS_SlideShow`/`FS_SlideShow` pipeline over `air.compile_options` it did not know
(`native_double_disable`, `native_long_long_disable`,
`native_wide_vectors_disable`), and the app does not survive the failed
pipeline. With a metal2vulkan that accepts them (it does, from `2db299f83`) it runs, but
showed a white screen beside `Could not decode the image data` errors from its
texture loading: the textures are PVR files, which Perry now reads, except the
ASTC one of its font. It then still crashes within seconds in its slideshow. So
preparing shaders ahead needs the translator to accept what an app ships, and
is also a cheap way to find such cases before the app runs.
