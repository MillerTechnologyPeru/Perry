// libate's functions that take an encoder, over the registry of encoders the
// provider keeps: an encoder is an object, so these find its formats by its
// address.

#include "CPerryASTC.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#define DARWIN_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

typedef struct encoder {
    const void *object;
    uint32_t texel_format, texel_alpha, block_format, block_alpha;
    struct encoder *next;
} encoder;

static encoder *encoders;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

int perry_ate_valid(uint32_t texel_format, uint32_t texel_alpha, uint32_t block_format, uint32_t block_alpha) {
    if (texel_format < 1 || texel_format >= PERRY_ATE_TEXEL_FORMAT_COUNT || texel_alpha > 2 || block_alpha > 2) return 0;
    return (block_format >= 1 && block_format <= 14) || (block_format >= 17 && block_format <= 30) ||
           (block_format >= 33 && block_format <= 42);
}

void perry_ate_register(const void *object, uint32_t texel_format, uint32_t texel_alpha, uint32_t block_format,
                        uint32_t block_alpha) {
    encoder *e = calloc(1, sizeof *e);
    if (!e) return;
    *e = (encoder){object, texel_format, texel_alpha, block_format, block_alpha, NULL};
    pthread_mutex_lock(&lock);
    e->next = encoders;
    encoders = e;
    pthread_mutex_unlock(&lock);
}

void perry_ate_unregister(const void *object) {
    pthread_mutex_lock(&lock);
    for (encoder **link = &encoders; *link; link = &(*link)->next)
        if ((*link)->object == object) {
            encoder *gone = *link;
            *link = gone->next;
            free(gone);
            break;
        }
    pthread_mutex_unlock(&lock);
}

/// A copy of the encoder's formats, or false for an object that is not one.
static int find(const void *object, encoder *out) {
    int found = 0;
    pthread_mutex_lock(&lock);
    for (encoder *e = encoders; e; e = e->next)
        if (e->object == object) { *out = *e; found = 1; break; }
    pthread_mutex_unlock(&lock);
    return found;
}

/// The footprint of any block format the encoder is created for; HDR ASTC (17...30) shares the LDR footprints.
static int footprint(uint32_t format, int *w, int *h) {
    if (format >= 17 && format <= 30) format -= 16;
    if (perry_ate_block_footprint(format, w, h)) return 1;
    if (format >= 33 && format <= 42) { *w = *h = 4; return 1; }
    return 0;
}

float perry_at_compress(const void *object, const perry_ate_texel_region *src, const perry_ate_block_buffer *dest,
                        float threshold, uint32_t flags) DARWIN_SYMBOL(at_encoder_compress_texels);
float perry_at_compress(const void *object, const perry_ate_texel_region *src, const perry_ate_block_buffer *dest,
                        float threshold, uint32_t flags) {
    (void)threshold;
    encoder e;
    if (!find(object, &e)) return -1;
    long error;
    float mse = perry_ate_compress(e.texel_format, e.texel_alpha, e.block_format, e.block_alpha, flags, src, dest, &error);
    return error ? (float)error : mse;
}

int perry_at_decompress(const void *object, const perry_ate_block_buffer *src, const perry_ate_texel_region *dest,
                        uint32_t flags) DARWIN_SYMBOL(at_encoder_decompress_texels);
int perry_at_decompress(const void *object, const perry_ate_block_buffer *src, const perry_ate_texel_region *dest,
                        uint32_t flags) {
    encoder e;
    if (!find(object, &e)) return -1;
    return (int)perry_ate_decompress(e.texel_format, e.texel_alpha, e.block_format, e.block_alpha, flags, src, dest);
}

perry_ate_size perry_at_block_counts(const void *object, perry_ate_size image) DARWIN_SYMBOL(at_encoder_get_block_counts);
perry_ate_size perry_at_block_counts(const void *object, perry_ate_size image) {
    encoder e;
    int w, h;
    if (!find(object, &e) || !footprint(e.block_format, &w, &h)) return (perry_ate_size){0, 0, 0};
    return (perry_ate_size){(image.x + w - 1) / w, (image.y + h - 1) / h, image.z};
}

perry_ate_size perry_at_block_dimensions(const void *object) DARWIN_SYMBOL(at_encoder_get_block_dimensions);
perry_ate_size perry_at_block_dimensions(const void *object) {
    encoder e;
    int w, h;
    if (!find(object, &e) || !footprint(e.block_format, &w, &h)) return (perry_ate_size){0, 0, 0};
    return (perry_ate_size){(uint32_t)w, (uint32_t)h, 1};
}

size_t perry_at_block_size(const void *object) DARWIN_SYMBOL(at_encoder_get_block_size);
size_t perry_at_block_size(const void *object) {
    encoder e;
    return find(object, &e) ? 16 : 0;
}

uint32_t perry_at_texel_format(const void *object) DARWIN_SYMBOL(at_encoder_get_texel_format);
uint32_t perry_at_texel_format(const void *object) {
    encoder e;
    return find(object, &e) ? e.texel_format : 0;
}

uint32_t perry_at_block_format(const void *object) DARWIN_SYMBOL(at_encoder_get_block_format);
uint32_t perry_at_block_format(const void *object) {
    encoder e;
    return find(object, &e) ? e.block_format : 0;
}

uint32_t perry_at_texel_alpha(const void *object) DARWIN_SYMBOL(at_encoder_get_texel_alpha);
uint32_t perry_at_texel_alpha(const void *object) {
    encoder e;
    return find(object, &e) ? e.texel_alpha : 0;
}

uint32_t perry_at_block_alpha(const void *object) DARWIN_SYMBOL(at_encoder_get_block_alpha);
uint32_t perry_at_block_alpha(const void *object) {
    encoder e;
    return find(object, &e) ? e.block_alpha : 0;
}

/// Compression needs the whole image at once for the larger ASTC footprints, as Apple's does.
bool perry_at_compression_monolithic(const void *object, uint32_t flags) DARWIN_SYMBOL(at_encoder_is_compression_monolithic);
bool perry_at_compression_monolithic(const void *object, uint32_t flags) {
    (void)flags;
    encoder e;
    return find(object, &e) && e.block_format >= 1 && e.block_format <= 14 && e.block_format != 1;
}

bool perry_at_decompression_monolithic(const void *object, uint32_t flags) DARWIN_SYMBOL(at_encoder_is_decompression_monolithic);
bool perry_at_decompression_monolithic(const void *object, uint32_t flags) {
    (void)object;
    (void)flags;
    return false;
}

void *perry_at_block_address(const void *object, perry_ate_size position, perry_ate_size image,
                             const perry_ate_block_buffer *buffer) DARWIN_SYMBOL(at_encoder_get_block_address);
void *perry_at_block_address(const void *object, perry_ate_size position, perry_ate_size image,
                             const perry_ate_block_buffer *buffer) {
    encoder e;
    int w, h;
    if (!buffer || !buffer->blocks || !find(object, &e) || !footprint(e.block_format, &w, &h)) return NULL;
    if (position.x >= image.x || position.y >= image.y || position.z >= image.z) return NULL;
    return (uint8_t *)buffer->blocks + position.z * buffer->slice_bytes + (position.y / h) * buffer->row_bytes + (position.x / w) * 16;
}

uint32_t perry_at_version(void) DARWIN_SYMBOL(at_encoder_get_version);
uint32_t perry_at_version(void) { return 196619; }
