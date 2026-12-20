# Plan: show OpenGL ES frames without copying them through the CPU

## Goal

On Snapdragon handhelds running ROCKNIX (Retroid Pocket Flip 2, Retroid Pocket 5), OpenGL ES games under Perry are held to about 50 fps. The cause is how a presented frame reaches the screen: today the frame is read back to the CPU, copied, and uploaded again.

The goal is to share the game's frame with SDL's renderer as a GPU buffer (a dma-buf), so the pixels never pass through the CPU. Two targets:

- **Bejeweled Classic HD:** at least 58 fps on screen.
- **Crazy Taxi:** frame rate no longer limited by Perry. It paces itself with `usleep`, so it may stay a little below 60.

In both, the main thread's CPU use should drop noticeably.

## How a frame reaches the screen today

1. **The game presents.** It draws into a renderbuffer, then calls `-[EAGLContext presentRenderbuffer:]`. That's `EAGLContext.presentRenderbuffer` in `Sources/PerryUIKit/OpenGLES.swift`.
2. **Perry reads the frame back.** `Renderbuffers.read` (same file) attaches the renderbuffer to a temporary framebuffer and calls `glReadPixels` into a CPU buffer: 8 MB at 1920×1080, 12.6 MB at 2048×1536. This read is about 70% of the main thread's time.
3. **The layer copies it.** The pixels go to the layer through `-[CALayer _perrySetPixels:width:height:opaque:]`, which is `CALayer.setPixels` in `Sources/PerryQuartzCore/CALayer.swift`. That calls `LivePixels.update`, which copies them again.
4. **The compositor uploads it.** `Compositor.drawLive` in `Sources/PerryQuartzCore/Compositor.swift` calls `SDL_UpdateTexture` on a streaming texture, then draws it flipped vertically, because GL rows are stored bottom first.

### Contexts and threads

- **App contexts:** EAGL contexts are EGL contexts on Mesa's **surfaceless** display (`GLES.display`, platform `0x31DD`).
- **SDL's context:** the SDL renderer (opengles2) has its own EGL context on the **Wayland** display. `Compositor.init` in `Sources/PerryUIKit/Compositor.swift` saves it as `rendererContext = EAGLContexts.save()`, and `EAGLContexts.Saved` holds that display and context.
- **No sharing:** the two displays can't share GL objects, so a dma-buf is the bridge.
- **Order of a compositor frame:** `Compositor.draw(_ windows:)` in UIKit runs on the main thread. It displays layers (the app's context is current here), then calls `Renderbuffers.collect()`, restores SDL's context, composites, and restores the app's context.
- **Threads:** a game may present on a background thread with its own context. Anything shared between `presentRenderbuffer` and the compositor needs a lock.

### What was tried

Commits 8e93d7e and bcf8fee on branch `bejeweled` added an asynchronous readback through a pixel buffer and a fence, opt-in with `PERRY_UIKIT_ASYNC_READBACK=1`. It measured **slower**: Bejeweled showed 41–44 fps instead of 49–51.

Mesa's freedreno appears to do the copy into the pixel buffer on the CPU, and mapping the buffer gives uncached memory, so the expensive copy remains either way. Keep that code as a fallback, but don't build on it.

Commit 727a783 put display-link ticks on a fixed schedule. Keep it.

### Extensions available on the device

Checked on the Flip, on the surfaceless display:
- `EGL_MESA_image_dma_buf_export`
- `EGL_EXT_image_dma_buf_import`
- `EGL_EXT_image_dma_buf_import_modifiers`
- `EGL_KHR_gl_texture_2D_image`
- `EGL_KHR_gl_renderbuffer_image`
- `EGL_KHR_image_base`

Check the Wayland display at run time; Mesa supports import there too.

To check a display from the device, use Python `ctypes` against `libEGL.so.1`. There's no `eglinfo` on ROCKNIX. The checking script is at `/tmp/egl.py` on the Flip.

## Design

At present, copy the frame on the GPU into one of a small ring of **front textures** owned by the app's context. Each front texture is exported once as a dma-buf. The compositor imports each one once, in SDL's context, as a GL texture. It wraps that texture as an SDL texture and draws it instead of streaming pixels.

### Why copy at all, instead of exporting the renderbuffer

- **Tearing:** the game draws into the same renderbuffer next frame while the compositor might still sample it.
- **Format:** renderbuffers may be RGB565 (`kEAGLColorFormatRGB565`), or tiled in ways the importer rejects.

A GPU-side copy into RGBA8 textures costs well under a millisecond and avoids both problems.

### Steps

#### 1. GL and EGL bindings (`Sources/PerryUIKit/OpenGLES.swift`, `enum GLES`)

Bind these the way the existing optional ones are bound, through the local `host` helper in `GLES.load()`: `dlsym` on libGLESv2, falling back to `eglGetProcAddress`. All are optional; if any is missing, use the current path.

**EGL:**

| Function | Signature |
|---|---|
| `eglCreateImageKHR` | `(EGLDisplay, EGLContext, EGLenum target, EGLClientBuffer, const EGLint *attribs) -> EGLImage` |
| `eglDestroyImageKHR` | |
| `eglExportDMABUFImageQueryMESA` | `(dpy, image, int *fourcc, int *num_planes, uint64_t *modifiers) -> Bool` |
| `eglExportDMABUFImageMESA` | `(dpy, image, int *fds, EGLint *strides, EGLint *offsets) -> Bool` |
| `eglQueryString` | for checking extensions |

**GL:**

| Function | Notes |
|---|---|
| `glGenTextures`, `glBindTexture`, `glTexImage2D`, `glTexParameteri`, `glDeleteTextures` | |
| `glCopyTexSubImage2D` | ES 2 core, so it works in ES 2 contexts. `glBlitFramebuffer` needs ES 3. |
| `glEGLImageTargetTexture2DOES` | GL_OES_EGL_image |
| `glActiveTexture` | |
| `glGetIntegerv(GL_TEXTURE_BINDING_2D 0x8069 / GL_ACTIVE_TEXTURE 0x84E0)` | to save and restore the app's state |

**Constants:**

| Constant | Value |
|---|---|
| `EGL_GL_TEXTURE_2D_KHR` | `0x30B1` |
| `EGL_LINUX_DMA_BUF_EXT` | `0x3270` |
| `EGL_LINUX_DRM_FOURCC_EXT` | `0x3271` |
| `EGL_DMA_BUF_PLANE0_FD_EXT` | `0x3272` |
| `EGL_DMA_BUF_PLANE0_OFFSET_EXT` | `0x3273` |
| `EGL_DMA_BUF_PLANE0_PITCH_EXT` | `0x3274` |
| `EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT` | `0x3443` |
| `EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT` | `0x3444` |
| `EGL_WIDTH` | `0x3057` |
| `EGL_HEIGHT` | `0x3056` |
| `EGL_NONE` | `0x3038` |
| `EGL_NO_CONTEXT` | for imports: nil |

Swift on Linux has no GL headers. Declare every function as an `@convention(c)` closure type, like the existing ones.

#### 2. Front textures and export, on the app's side (`Renderbuffers`)

Add a `Share` class next to `Readback`. Key it by EGL context handle and renderbuffer, the same key as `Readback`.

- **Ring:** three front textures, each RGBA8 at the renderbuffer's size (`glTexImage2D` with nil data, linear filtering, clamp to edge). Rebuild them when the size changes.
- **Export each front texture once:**
  - `eglCreateImageKHR(GLES.display, appContext, EGL_GL_TEXTURE_2D_KHR, texture as client buffer, [EGL_NONE])`
  - `eglExportDMABUFImageQueryMESA`, which must report one plane
  - `eglExportDMABUFImageMESA`, giving the fd, stride, offset, fourcc and modifier
  - Keep these in a `SharedFrame` record: fd, width, height, stride, offset, fourcc, modifier, plus a generation counter.
- **At present:**
  1. Save the framebuffer, renderbuffer, texture-2D binding and active texture unit.
  2. Bind the persistent framebuffer with the renderbuffer attached, as `Readback.framebuffer` does now.
  3. Bind the next front texture and call `glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, w, h)`.
  4. Restore the bindings, then `glFlush()`.
  5. Publish under a lock: "the latest frame is front `i`, generation `g`".
- **Reusing a front:** only reuse one after the compositor has shown a *newer* frame. Use the existing `-[CALayer _perryPixelsShown]` idea, extended to a per-front "shown generation", or let the compositor report back the front index it last drew. If no front is free, skip this present; it wouldn't be seen.
- **Synchronization:** Mesa's msm driver attaches implicit fences to exported buffers on flush. If you see torn or stale frames, add `EGL_ANDROID_native_fence_sync` (export a sync fd) or `glFinish` as a first check.

#### 3. Hand the frame to the layer

Add a QuartzCore method in `Sources/PerryQuartzCore/CALayer.swift`, declared on the UIKit side in `Sources/PerryUIKit/QuartzCore.swift` with the other `_perry` methods:

```
-[CALayer _perrySetSharedFrame:(int)fd width:height:stride:offset:fourcc:(uint32)modifier:(uint64)opaque:(BOOL)slot:(int)generation:(int)]
```

It stores a `SharedFrame`-like value in `LayerState`, replacing `livePixels`. For the ObjC signature, an easy route is a pointer to a C struct defined in a shared header, such as `CPerryGeometry`. Since the struct crosses providers, both sides must agree on its layout.

#### 4. Import and draw in the compositor (`Sources/PerryQuartzCore/Compositor.swift`)

SDL's context is current here. Per layer, keep a cache keyed by (fd, width, height), holding the EGL image, GL texture and SDL texture.

- **Import once per front texture:**
  - `eglCreateImageKHR(sdlDisplay, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, nil, attributes)`, with the fd, offset, pitch, fourcc and modifier from step 2.
  - Generate a GL texture, then `glBindTexture` and `glEGLImageTargetTexture2DOES(GL_TEXTURE_2D, image)`.
  - Wrap it with `SDL_CreateTextureWithProperties(renderer, props)`:
    - `SDL_PROP_TEXTURE_CREATE_FORMAT_NUMBER` (`"SDL.texture.create.format"`) = `SDL_PIXELFORMAT_ABGR8888`
    - `SDL_PROP_TEXTURE_CREATE_ACCESS_NUMBER` = static
    - width and height
    - `SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_NUMBER` (`"SDL.texture.create.opengles2.texture"`) = the GL texture name
  - Bind `SDL_CreateProperties`, `SDL_SetNumberProperty`, `SDL_DestroyProperties` and `SDL_CreateTextureWithProperties` with the other SDL functions in that file.
- **SDL's EGL display:** QuartzCore doesn't have UIKit's `rendererContext`. Either pass the display in (add an argument to `_PerryCAComposite` and update its caller, `Compositor.draw` in UIKit), or call `eglGetCurrentDisplay()` inside the compositor while SDL's context is current.
- **Drawing:** draw the SDL texture exactly as `drawLive` draws the streaming one: flipped vertically, with blend, alpha and color mods. Record the slot and generation shown, so the app's side can reuse fronts.
- **When frames stop:** destroy cached SDL textures, GL textures and EGL images once a layer no longer shows a shared frame. Close the fds when the app side rebuilds its ring.

#### 5. Fallback and switch

Use the shared path only when all of these hold:
- the functions are bound;
- the surfaceless display has the export extension;
- SDL's display has `EGL_EXT_image_dma_buf_import`;
- the renderer is opengles2 (`SDL_GetRendererName`).

Otherwise keep the current synchronous readback. `PERRY_UIKIT_ZERO_COPY=0` should force the old path for comparison. Log once which path is in use (`uikitWarning`), like "live view composited by SDL's opengles2 renderer".

Snapshots (`PERRY_UIKIT_SNAPSHOT`) and `Renderbuffers.image` still need CPU pixels. Keep them on the old read path.

## Verifying

- **Devices:**
  - Retroid Pocket Flip 2 at `root@192.168.4.63`, ports in `/storage/roms/ports`.
  - Retroid Pocket 5 at `root@192.168.4.69`, ports on the SD card at `/storage/roms/ports`.
- **Test games:**
  - Crazy Taxi: `crazytaxi/`, launcher `Crazy Taxi.sh`. It runs a demo with no input.
  - Bejeweled Classic HD: `bejeweledclassichd/`, launcher `Bejeweled Classic HD.sh`. It uses `PERRY_UIKIT_SCREEN=ipad`, so frames are 2048×1536. Scripted taps start a Classic game: `PERRY_UIKIT_TAPS="$(for i in $(seq 1 25); do printf '1,1;'; done)700,500"`.
- **Launching over SSH:** stop whatever is running first. Never overwrite a launcher script while it runs: bash reads scripts incrementally, and the game launches a second time.

  ```
  killall -9 perry gptokeyb
  cd /storage/roms/ports
  (XDG_RUNTIME_DIR=/run/0-runtime-dir WAYLAND_DISPLAY=wayland-1 PERRY_UIKIT_FPS=1 setsid "./Crazy Taxi.sh" > /tmp/out.txt 2>&1 < /dev/null &)
  ```

  Read `<port>/log.txt`. `PERRY_UIKIT_FPS=1` prints `screen N fps  GL N fps` every second.
- **Baselines with the current code:**
  - Crazy Taxi: screen and GL both about 52.
  - Bejeweled: screen 49–51, GL 92.
- **Profiling:**
  - `perf record -t <main tid> -F 1000 -- sleep 5`, then `perf report --sort dso,sym`. The libc `memcpy` at offset `0xaf1xx` should disappear.
  - `top -H -p <pid>` for per-thread CPU.
- **Screenshots:** `XDG_RUNTIME_DIR=/run/0-runtime-dir WAYLAND_DISPLAY=wayland-1 grim -s 0.5 /tmp/s.png`, then copy it back. Check the image isn't upside down, mirrored, or showing stale or torn frames.
- **Regression checks:**
  - Shantae (`shantaeriskysrevenge/`) and Sonic 4 Episode II (`sonic4ep2/`) still render.
  - Turning the device's screen off and on, and suspending, don't crash.
  - With `PERRY_UIKIT_ZERO_COPY=0`, behavior matches today's.

## Building and deploying

- **Build:** in Docker, Swift 6.4. The Docker CLI is `/Applications/Docker.app/Contents/Resources/bin/docker`. Start Docker with `open -a Docker` if it's down.

  ```
  docker run --rm -v "$PWD":/perry -w /perry perry-dev sh -c 'swift build -c release --scratch-path .build/linux --product PerryUIKit'
  ```

  Products land in `.build/linux/release/lib<Product>.so`. This change touches `PerryUIKit` and `PerryQuartzCore`.
- **Deploy:** `scp` the `.so` files into `<port>/bin/` on each device.
- **Source:** work in the worktree `.build/avtest`, branch `bejeweled`, which is rebased on `master`. Make a new branch from it for this work.

## Rules for this repository

- One commit per file, each with its own message.
- Never mention Claude in commits or pull requests: no Co-Authored-By trailers, no "Generated with" lines.
- Push over HTTPS:

  ```
  git -c credential.helper='!gh auth git-credential' push https://github.com/MillerTechnologyPeru/Perry.git <branch>
  ```

  SSH push fails from this shell.
- Don't commit snapshot PNGs.
- Copy only MIT-licensed code into the repository; use Apache-licensed projects as SwiftPM dependencies.
- Follow the existing comment style. Comments say what the code does and why, in plain prose; they don't narrate the change.

## Risks and open questions

- **Format and modifiers:** if `eglExportDMABUFImageQueryMESA` reports a tiled (UBWC) modifier, the import must pass it through. If import fails with that modifier, create the front textures linear. Mesa may need `GL_EXT_memory_object` or a `DRM_FORMAT_MOD_LINEAR` hint, or the export can come from a GBM buffer created linear and imported into both contexts. Try the plain path first.
- **ES 1.1 contexts:** some old games use OpenGL ES 1.1, which lacks framebuffer objects in core (they're `GL_OES_framebuffer_object`). Check `EAGLContext`'s API and keep those on the old path if needed.
- **Several presenting layers:** keep each layer's ring separate.
- **fd limits:** three fds per layer is fine. Don't re-export every frame.
