#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// QuickTime's TIFF and Exif user-data items hold big-endian tag values.
enum {
    tiff_user_data = 0x74690000,
    exif_user_data = 0x65780000,
    orientation_user_data = tiff_user_data | 0x0112,
    exif_ifd_pointer = 0x8769,
    exif_max_payload = 65533,
    tiff_ascii = 2, tiff_short = 3, tiff_long = 4, tiff_rational = 5,
    tiff_undefined = 7, tiff_signed_rational = 10,
};

typedef struct {
    uint32_t code;
    uint16_t format;
    uint32_t text_code;
} ExifTag;

// Sorted in tag order within each directory. Image sizes and thumbnails
// describe the encoded image and are deliberately not copied from the input.
static const ExifTag exif_tags[] = {
    {tiff_user_data | 0x010e, tiff_ascii, 0xa9696e66}, // description
    {tiff_user_data | 0x010f, tiff_ascii, 0xa96d616b}, // make
    {tiff_user_data | 0x0110, tiff_ascii, 0xa96d6f64}, // model
    {orientation_user_data, tiff_short, 0},
    {tiff_user_data | 0x0131, tiff_ascii, 0xa9737772}, // software
    {tiff_user_data | 0x0132, tiff_ascii, 0},
    {tiff_user_data | 0x013b, tiff_ascii, 0xa9415254}, // artist
    {tiff_user_data | 0x8298, tiff_ascii, 0xa9637079}, // copyright
    {exif_user_data | 0x829a, tiff_rational, 0}, // exposure time
    {exif_user_data | 0x829d, tiff_rational, 0}, // f-number
    {exif_user_data | 0x8822, tiff_short, 0},
    {exif_user_data | 0x8827, tiff_short, 0}, // ISO
    {exif_user_data | 0x9000, tiff_undefined, 0}, // Exif version
    {exif_user_data | 0x9003, tiff_ascii, 0}, // original capture time
    {exif_user_data | 0x9004, tiff_ascii, 0},
    {exif_user_data | 0x9201, tiff_signed_rational, 0},
    {exif_user_data | 0x9202, tiff_rational, 0},
    {exif_user_data | 0x9204, tiff_signed_rational, 0},
    {exif_user_data | 0x9207, tiff_short, 0},
    {exif_user_data | 0x9208, tiff_short, 0},
    {exif_user_data | 0x9209, tiff_short, 0},
    {exif_user_data | 0x920a, tiff_rational, 0}, // focal length
    {exif_user_data | 0xa403, tiff_short, 0},
    {exif_user_data | 0xa405, tiff_short, 0},
    {exif_user_data | 0xa434, tiff_ascii, 0}, // lens model
};

static uint16_t exif_u16(const uint8_t *p, bool little) {
    return (uint16_t)(p[little] << 8 | p[!little]);
}

static uint32_t exif_u32(const uint8_t *p, bool little) {
    return (uint32_t)exif_u16(p + (little ? 2 : 0), little) << 16 | exif_u16(p + (little ? 0 : 2), little);
}

static void exif_put16(uint8_t *p, uint16_t value) {
    p[0] = value >> 8;
    p[1] = value;
}

static void exif_put32(uint8_t *p, uint32_t value) {
    exif_put16(p, value >> 16);
    exif_put16(p + 2, value);
}

static size_t exif_unit(uint16_t format) {
    switch (format) {
    case tiff_short: return 2;
    case tiff_long: return 4;
    case tiff_rational: case tiff_signed_rational: return 8;
    default: return 1;
    }
}

static const ExifTag *exif_tag(uint32_t code) {
    for (size_t i = 0; i < sizeof exif_tags / sizeof exif_tags[0]; ++i)
        if (exif_tags[i].code == code || (code && exif_tags[i].text_code == code)) return exif_tags + i;
    return NULL;
}

typedef int (*ExifVisitor)(void *context, const ExifTag *tag, const uint8_t *value, size_t size);

enum { exif_ok, exif_no_memory = -1, exif_too_large = -2 };

static int read_exif_directory(void *context, ExifVisitor visit, const uint8_t *tiff, size_t length,
                                    uint32_t offset, bool little, uint32_t prefix, uint32_t *subdirectory) {
    if (offset < 8 || offset > length - 2) return exif_ok;
    uint16_t count = exif_u16(tiff + offset, little);
    if (count > (length - offset - 2) / 12) return exif_ok;
    const uint8_t *entry = tiff + offset + 2;
    for (uint16_t i = 0; i < count; ++i, entry += 12) {
        uint16_t tag = exif_u16(entry, little), format = exif_u16(entry + 2, little);
        uint32_t elements = exif_u32(entry + 4, little);
        if (tag == exif_ifd_pointer && subdirectory && format == tiff_long && elements == 1) {
            *subdirectory = exif_u32(entry + 8, little);
            continue;
        }
        const ExifTag *known = exif_tag(prefix | tag);
        if (!known || known->format != format || !elements) continue;
        size_t unit = exif_unit(format);
        if (elements > length / unit) continue;
        size_t size = elements * unit;
        uint32_t value_offset = size <= 4 ? (uint32_t)(entry + 8 - tiff) : exif_u32(entry + 8, little);
        if (value_offset > length - size) continue;
        const uint8_t *value = tiff + value_offset;
        if (known->code == orientation_user_data &&
            (elements != 1 || exif_u16(value, little) < 1 || exif_u16(value, little) > 8)) continue;
        uint8_t *converted = NULL;
        if (little && unit > 1) {
            converted = malloc(size);
            if (!converted) return exif_no_memory;
            size_t word = unit == 2 ? 2 : 4; // each half of a rational is a separate word
            for (size_t j = 0; j < size; j += word)
                for (size_t k = 0; k < word; ++k) converted[j + k] = value[j + word - 1 - k];
            value = converted;
        }
        int result = visit(context, known, value, size);
        free(converted);
        if (result != exif_ok) return result;
    }
    return exif_ok;
}

static int read_exif(void *context, ExifVisitor visit, const uint8_t *bytes, size_t length) {
    if (!bytes || length < 14 || memcmp(bytes, "Exif\0\0", 6)) return exif_ok;
    const uint8_t *tiff = bytes + 6;
    length -= 6;
    bool little = !memcmp(tiff, "II", 2);
    if ((!little && memcmp(tiff, "MM", 2)) || exif_u16(tiff + 2, little) != 42) return exif_ok;
    uint32_t subdirectory = 0;
    int result = read_exif_directory(context, visit, tiff, length, exif_u32(tiff + 4, little), little,
                                         tiff_user_data, &subdirectory);
    return result == exif_ok && subdirectory
        ? read_exif_directory(context, visit, tiff, length, subdirectory, little, exif_user_data, NULL) : result;
}

typedef struct {
    const uint8_t *bytes;
    size_t length;
    bool terminator;
} ExifValue;

static void write_exif_entry(uint8_t *tiff, uint8_t *entry, const ExifTag *tag, ExifValue value, size_t *offset) {
    size_t length = value.length + value.terminator;
    exif_put16(entry, tag->code);
    exif_put16(entry + 2, tag->format);
    exif_put32(entry + 4, length / exif_unit(tag->format));
    uint8_t *destination = entry + 8;
    if (length > 4) {
        exif_put32(destination, *offset);
        destination = tiff + *offset;
        *offset += (length + 1) & ~(size_t)1;
    }
    memcpy(destination, value.bytes, value.length);
}

static int write_exif(const ExifValue *values, uint8_t **bytes, size_t *length) {
    *bytes = NULL;
    *length = 0;
    uint16_t main_count = 0, sub_count = 0;
    size_t extra = 0;
    for (size_t i = 0; i < sizeof exif_tags / sizeof exif_tags[0]; ++i) {
        size_t size = values[i].length + values[i].terminator;
        if (!size) continue;
        if ((exif_tags[i].code & 0xffff0000) == tiff_user_data) ++main_count;
        else ++sub_count;
        if (size > 4) extra += (size + 1) & ~(size_t)1;
    }
    if (!main_count && !sub_count) return exif_ok;

    size_t sub_offset = 8 + 6 + (main_count + (sub_count != 0)) * 12;
    size_t value_offset = sub_offset + (sub_count ? 6 + sub_count * 12 : 0);
    if (value_offset + extra + 6 > exif_max_payload) return exif_too_large;
    uint8_t *out = calloc(value_offset + extra + 6, 1);
    if (!out) return exif_no_memory;
    memcpy(out, "Exif\0\0MM", 8);
    uint8_t *tiff = out + 6, *main_entry = tiff + 10;
    uint8_t *sub_entry = sub_count ? tiff + sub_offset + 2 : NULL;
    exif_put16(tiff + 2, 42);
    exif_put32(tiff + 4, 8);
    exif_put16(tiff + 8, main_count + (sub_count != 0));
    if (sub_count) exif_put16(tiff + sub_offset, sub_count);
    for (size_t i = 0; i < sizeof exif_tags / sizeof exif_tags[0]; ++i) {
        if (!values[i].length) continue;
        bool main = (exif_tags[i].code & 0xffff0000) == tiff_user_data;
        uint8_t **entry = main ? &main_entry : &sub_entry;
        write_exif_entry(tiff, *entry, &exif_tags[i], values[i], &value_offset);
        *entry += 12;
    }
    if (sub_count) {
        exif_put16(main_entry, exif_ifd_pointer);
        exif_put16(main_entry + 2, tiff_long);
        exif_put32(main_entry + 4, 1);
        exif_put32(main_entry + 8, sub_offset);
    }
    *bytes = out;
    *length = value_offset + 6;
    return exif_ok;
}
