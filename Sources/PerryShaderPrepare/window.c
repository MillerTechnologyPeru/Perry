// The window perry-shader-prepare shows while it works, on SDL3 opened at
// run time, drawn with SDL's built-in debug font.

#define _GNU_SOURCE
#include "window.h"

#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct sdl_rect {
    float x, y, w, h;
} sdl_rect;

/// SDL_Event is a union of 128 bytes that starts with its type; the fields
/// read here are at the offsets of SDL3's event structures.
typedef union sdl_event {
    uint32_t type;
    uint8_t bytes[128];
} sdl_event;

enum {
    sdl_init_video = 0x20,
    event_quit = 0x100,
    event_key_down = 0x300,
    event_window_close_requested = 0x210,
    event_mouse_button_down = 0x401,
    key_escape = 0x1b,
    key_return = 0x0d,
};

typedef struct sdl_api {
    bool (*init)(uint32_t);
    void (*quit)(void);
    void *(*create_window)(const char *, int, int, uint64_t);
    void (*destroy_window)(void *);
    void *(*create_renderer)(void *, const char *);
    void (*destroy_renderer)(void *);
    bool (*set_color)(void *, uint8_t, uint8_t, uint8_t, uint8_t);
    bool (*clear)(void *);
    bool (*fill_rect)(void *, const sdl_rect *);
    bool (*draw_rect)(void *, const sdl_rect *);
    bool (*debug_text)(void *, float, float, const char *);
    bool (*set_scale)(void *, float, float);
    bool (*present)(void *);
    bool (*wait_event)(sdl_event *, int32_t);
    void *(*read_pixels)(void *, const void *);
    bool (*save_bmp)(void *, const char *);
    void (*destroy_surface)(void *);
} sdl_api;

static bool load_sdl(sdl_api *api) {
    void *library = dlopen("libSDL3.so.0", RTLD_NOW | RTLD_LOCAL);
    if (!library)
        library = dlopen("libSDL3.so", RTLD_NOW | RTLD_LOCAL);
    if (!library)
        return false;
#define BIND(field, name) if (!(*(void **)&api->field = dlsym(library, name))) return false;
    BIND(init, "SDL_Init")
    BIND(quit, "SDL_Quit")
    BIND(create_window, "SDL_CreateWindow")
    BIND(destroy_window, "SDL_DestroyWindow")
    BIND(create_renderer, "SDL_CreateRenderer")
    BIND(destroy_renderer, "SDL_DestroyRenderer")
    BIND(set_color, "SDL_SetRenderDrawColor")
    BIND(clear, "SDL_RenderClear")
    BIND(fill_rect, "SDL_RenderFillRect")
    BIND(draw_rect, "SDL_RenderRect")
    BIND(debug_text, "SDL_RenderDebugText")
    BIND(set_scale, "SDL_SetRenderScale")
    BIND(present, "SDL_RenderPresent")
    BIND(wait_event, "SDL_WaitEventTimeout")
#undef BIND
    // For PERRY_SHADER_PREPARE_SNAPSHOT only.
    *(void **)&api->read_pixels = dlsym(library, "SDL_RenderReadPixels");
    *(void **)&api->save_bmp = dlsym(library, "SDL_SaveBMP");
    *(void **)&api->destroy_surface = dlsym(library, "SDL_DestroySurface");
    return true;
}

// The window is `width` by `height` points, drawn at `scale` so that SDL's
// 8-pixel font is readable.
#define SCALE 1.5f
#define WIDTH 340
#define HEIGHT 170
#define CHARACTERS 40

/// Draws `text` wrapped at CHARACTERS columns from (x, y); the y below it.
static float draw_wrapped(const sdl_api *sdl, void *renderer, float x, float y, const char *text) {
    char line[CHARACTERS + 1];
    const char *cursor = text;
    while (*cursor) {
        while (*cursor == ' ')
            cursor++;
        size_t length = strnlen(cursor, CHARACTERS);
        if (length == CHARACTERS && cursor[length]) {
            size_t space = length;
            while (space > 0 && cursor[space] != ' ')
                space--;
            if (space > 0)
                length = space;
        }
        memcpy(line, cursor, length);
        line[length] = 0;
        sdl->debug_text(renderer, x, y, line);
        y += 11;
        cursor += length;
    }
    return y;
}

window_result window_run(const char *app_name, window_poll poll, void *context) {
    sdl_api sdl;
    if (!load_sdl(&sdl) || !sdl.init(sdl_init_video))
        return window_unavailable;
    void *window = sdl.create_window("Preparing graphics", (int)(WIDTH * SCALE), (int)(HEIGHT * SCALE), 0);
    void *renderer = window ? sdl.create_renderer(window, NULL) : NULL;
    if (!renderer) {
        if (window)
            sdl.destroy_window(window);
        sdl.quit();
        return window_unavailable;
    }
    sdl.set_scale(renderer, SCALE, SCALE);

    char explanation[512];
    snprintf(explanation, sizeof(explanation),
             "%s uses Apple's Metal. Perry is finding its shaders and converting them for this device's GPU. This "
             "happens on the first launch and after updates.",
             app_name);
    const sdl_rect button = { WIDTH / 2.0f - 30, HEIGHT - 28, 60, 18 };
    window_result result = window_finished;
    for (;;) {
        char status[160] = "";
        double fraction = -1;
        bool done = poll(context, status, sizeof(status), &fraction);

        sdl.set_color(renderer, 0x2b, 0x2b, 0x2e, 0xff);
        sdl.clear(renderer);
        sdl.set_color(renderer, 0xff, 0xff, 0xff, 0xff);
        sdl.debug_text(renderer, 14, 12, "Preparing graphics");
        sdl.set_color(renderer, 0xc8, 0xc8, 0xc8, 0xff);
        float y = draw_wrapped(&sdl, renderer, 14, 32, explanation);
        sdl.set_color(renderer, 0xff, 0xff, 0xff, 0xff);
        draw_wrapped(&sdl, renderer, 14, y + 6, status);
        const sdl_rect track = { 14, HEIGHT - 52, WIDTH - 28, 6 };
        sdl.set_color(renderer, 0x55, 0x55, 0x58, 0xff);
        sdl.fill_rect(renderer, &track);
        if (fraction >= 0) {
            sdl_rect bar = track;
            bar.w = (float)(track.w * (fraction > 1 ? 1 : fraction));
            sdl.set_color(renderer, 0x4c, 0x9a, 0xff, 0xff);
            sdl.fill_rect(renderer, &bar);
        }
        sdl.set_color(renderer, 0xff, 0xff, 0xff, 0xff);
        sdl.draw_rect(renderer, &button);
        sdl.debug_text(renderer, button.x + 16, button.y + 5, "Skip");
        const char *snapshot = getenv("PERRY_SHADER_PREPARE_SNAPSHOT");
        if (snapshot && *snapshot && sdl.read_pixels && sdl.save_bmp && sdl.destroy_surface) {
            struct timespec time;
            clock_gettime(CLOCK_MONOTONIC, &time);
            double seconds = (double)time.tv_sec + (double)time.tv_nsec / 1e9;
            static double last;
            if (done || seconds - last >= 0.5) {
                last = seconds;
                void *surface = sdl.read_pixels(renderer, NULL);
                if (surface) {
                    sdl.save_bmp(surface, snapshot);
                    sdl.destroy_surface(surface);
                }
            }
        }
        sdl.present(renderer);
        if (done)
            break;

        sdl_event event;
        bool skipped = false;
        if (sdl.wait_event(&event, 50)) {
            do {
                if (event.type == event_quit || event.type == event_window_close_requested) {
                    skipped = true;
                } else if (event.type == event_key_down) {
                    uint32_t key;
                    memcpy(&key, event.bytes + 28, sizeof(key));
                    skipped |= key == key_escape || key == key_return;
                } else if (event.type == event_mouse_button_down) {
                    float x, y2;
                    memcpy(&x, event.bytes + 28, sizeof(x));
                    memcpy(&y2, event.bytes + 32, sizeof(y2));
                    x /= SCALE;
                    y2 /= SCALE;
                    skipped |= x >= button.x && x <= button.x + button.w && y2 >= button.y && y2 <= button.y + button.h;
                }
            } while (!skipped && sdl.wait_event(&event, 0));
        }
        if (skipped) {
            result = window_skipped;
            break;
        }
    }
    sdl.destroy_renderer(renderer);
    sdl.destroy_window(window);
    sdl.quit();
    return result;
}
