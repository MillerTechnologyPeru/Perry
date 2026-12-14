#include "../CPerryImageIO/Exif.h"

static int add_exif_user_data(void *context, const ExifTag *tag, const uint8_t *value, size_t size) {
    return append_user_data(context, tag->text_code ? tag->text_code : tag->code, value, size);
}

static OSStatus exif_status(int result) {
    if (result == exif_no_memory) return memFullErr;
    if (result == exif_too_large) return paramErr;
    return result;
}

static OSStatus encode_exif(const MovieUserData *data, uint8_t **bytes, size_t *length) {
    ExifValue values[sizeof exif_tags / sizeof exif_tags[0]] = {0};
    for (const MovieUserDataItem *item = data ? data->first : NULL; item; item = item->next) {
        const ExifTag *tag = exif_tag(item->type);
        if (!tag || !item->length || item->length > exif_max_payload || item->length % exif_unit(tag->format)) continue;
        if (tag->code == orientation_user_data &&
            (item->length != 2 || exif_u16(item->bytes, false) < 1 || exif_u16(item->bytes, false) > 8)) continue;
        // Legacy text items can carry a length and language before the text.
        const uint8_t *value = item->bytes;
        size_t size = item->length;
        if (item->type == tag->text_code && size >= 4 && exif_u16(value, false) == size - 4) {
            value += 4;
            size -= 4;
        }
        if (size) values[tag - exif_tags] = (ExifValue){value, size, tag->format == tiff_ascii && value[size - 1] != 0};
    }
    return exif_status(write_exif(values, bytes, length));
}
