// `perry --report`: a line-oriented description of what an app needs, used
// as the API to-do list. Every line starts with a keyword so output can be
// filtered with grep and diffed between Perry versions. `--report=json` has
// the same lists, by the same keywords, as one JSON object.

#define _GNU_SOURCE
#include "image.h"
#include "log.h"

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct string_list {
    char **items;
    size_t count, capacity;
} string_list;

static void list_add(string_list *list, const char *fmt, ...) __attribute__((format(printf, 2, 3)));

static void list_add(string_list *list, const char *fmt, ...) {
    if (list->count == list->capacity) {
        list->capacity = list->capacity ? list->capacity * 2 : 64;
        list->items = realloc(list->items, sizeof(char *) * list->capacity);
    }
    va_list args;
    va_start(args, fmt);
    if (vasprintf(&list->items[list->count], fmt, args) >= 0)
        list->count++;
    va_end(args);
}

static int compare_strings(const void *a, const void *b) {
    return strcmp(*(char *const *)a, *(char *const *)b);
}

// Prints sorted, de-duplicated lines and frees the list.
static void list_flush(string_list *list) {
    qsort(list->items, list->count, sizeof(char *), compare_strings);
    for (size_t i = 0; i < list->count; i++) {
        if (i == 0 || strcmp(list->items[i], list->items[i - 1]) != 0)
            puts(list->items[i]);
    }
    for (size_t i = 0; i < list->count; i++)
        free(list->items[i]);
    free(list->items);
    memset(list, 0, sizeof(*list));
}

static void format_version(uint32_t v, char *out, size_t size) {
    if (v & 0xff)
        snprintf(out, size, "%u.%u.%u", v >> 16, (v >> 8) & 0xff, v & 0xff);
    else
        snprintf(out, size, "%u.%u", v >> 16, (v >> 8) & 0xff);
}

static bool in_image(const perry_image *image, const void *p) {
    const uint8_t *start = perry_image_vmaddr(image, image->vm_start);
    return (const uint8_t *)p >= start && (const uint8_t *)p < start + image->vm_size;
}

// MARK: - Objective-C metadata

// Offsets in Apple's runtime structures, by pointer width.
#if defined(__LP64__)
enum {
    CLASS_DATA_OFFSET = 32,         // objc_class.bits
    CLASS_RO_NAME_OFFSET = 24,      // class_ro_t.name
    CLASS_RO_PROTOCOLS_OFFSET = 40, // class_ro_t.baseProtocols
    PROTOCOL_NAME_OFFSET = 8,       // protocol_t.mangledName
    CATEGORY_NAME_OFFSET = 0,       // category_t.name
    CATEGORY_CLASS_OFFSET = 8,      // category_t.cls
    CATEGORY_PROTOCOLS_OFFSET = 32, // category_t.protocols
};
#define CLASS_DATA_MASK 0x00007ffffffffff8ull
#else
enum {
    CLASS_DATA_OFFSET = 16,
    CLASS_RO_NAME_OFFSET = 16,      // class_ro_t has no padding after instanceSize
    CLASS_RO_PROTOCOLS_OFFSET = 24,
    PROTOCOL_NAME_OFFSET = 4,
    CATEGORY_NAME_OFFSET = 0,
    CATEGORY_CLASS_OFFSET = 4,
    CATEGORY_PROTOCOLS_OFFSET = 16,
};
#define CLASS_DATA_MASK 0xfffffffcull
#endif

static const uint8_t *class_ro(const perry_image *image, const uint8_t *cls) {
    if (!cls || !in_image(image, cls))
        return NULL;
    uint64_t bits = *(const uintptr_t *)(cls + CLASS_DATA_OFFSET);
    const uint8_t *ro = (const uint8_t *)(uintptr_t)(bits & CLASS_DATA_MASK);
    // A realized class's bits point at the class_rw_t the runtime made
    // (RW_REALIZED in its flags), whose second word is the class_ro_t.
    if (ro && !in_image(image, ro) && (*(const uint32_t *)ro & 0x80000000u))
        ro = (const uint8_t *)(*(const uintptr_t *)(ro + 8) & ~(uintptr_t)1);
    return in_image(image, ro) ? ro : NULL;
}

static const char *class_name(const perry_image *image, const uint8_t *cls) {
    const uint8_t *ro = class_ro(image, cls);
    if (!ro)
        return NULL;
    const char *name = *(const char *const *)(ro + CLASS_RO_NAME_OFFSET);
    return in_image(image, name) ? name : NULL;
}

static const char *protocol_name(const perry_image *image, const uint8_t *proto) {
    if (!proto || !in_image(image, proto))
        return NULL;
    const char *name = *(const char *const *)(proto + PROTOCOL_NAME_OFFSET);
    return in_image(image, name) ? name : NULL;
}

// Reports each protocol in a protocol_list_t: a pointer-sized count followed by
// protocol_t pointers. Protocols are always emitted in the image that uses
// them, so the names are local even for NSObject.
static void report_protocol_list(const perry_image *image, const uintptr_t *list, const char *kind,
                                 const char *owner, string_list *out) {
    if (!list || !in_image(image, list))
        return;
    const void *const *protos = (const void *const *)(list + 1);
    for (uintptr_t i = 0; i < list[0] && in_image(image, &protos[i]); i++) {
        const char *name = protocol_name(image, protos[i]);
        list_add(out, "%s\t%s\t%s", kind, owner, name ? name : "?");
    }
}

static void report_conformances(const perry_image *image, const uint8_t *cls, const char *cls_name,
                                string_list *out) {
    const uint8_t *ro = class_ro(image, cls);
    if (ro)
        report_protocol_list(image, *(const uintptr_t *const *)(ro + CLASS_RO_PROTOCOLS_OFFSET),
                             "objc-class-conforms", cls_name, out);
}

static const void *const *section_pointers(const perry_image *image, const char *sectname, size_t *count) {
    // Objective-C sections live in __DATA, __DATA_CONST or __DATA_DIRTY.
    const section_t *sect = perry_image_section(image, NULL, sectname);
    if (!sect) {
        *count = 0;
        return NULL;
    }
    *count = sect->size / sizeof(void *);
    return perry_image_vmaddr(image, sect->addr);
}

static const char *strip_prefix(const char *s, const char *prefix) {
    size_t len = strlen(prefix);
    return strncmp(s, prefix, len) == 0 ? s + len : NULL;
}

static void report_objc(const perry_image *image, string_list *out) {
    size_t count;
    const void *const *ptrs;

    ptrs = section_pointers(image, "__objc_classlist", &count);
    for (size_t i = 0; i < count; i++) {
        const char *name = class_name(image, ptrs[i]);
        list_add(out, "objc-class-defined\t%s", name ? name : "?");
        report_conformances(image, ptrs[i], name ? name : "?", out);
    }

    ptrs = section_pointers(image, "__objc_protolist", &count);
    for (size_t i = 0; i < count; i++) {
        const char *name = protocol_name(image, ptrs[i]);
        list_add(out, "objc-protocol-defined\t%s", name ? name : "?");
    }

    ptrs = section_pointers(image, "__objc_catlist", &count);
    for (size_t i = 0; i < count; i++) {
        const uint8_t *cat = ptrs[i];
        if (!in_image(image, cat))
            continue;
        const char *cat_name = *(const char *const *)(cat + CATEGORY_NAME_OFFSET);
        const void *const *cls_slot = (const void *const *)(cat + CATEGORY_CLASS_OFFSET);
        const char *cls = class_name(image, *cls_slot);
        const char *bound = perry_bind_name_at(cls_slot);
        if (!cls && bound)
            cls = strip_prefix(bound, "_OBJC_CLASS_$_");
        char owner[256];
        snprintf(owner, sizeof owner, "%s(%s)", cls ? cls : "?", in_image(image, cat_name) ? cat_name : "?");
        list_add(out, "objc-category\t%s", owner);
        report_protocol_list(image, *(const uintptr_t *const *)(cat + CATEGORY_PROTOCOLS_OFFSET),
                             "objc-category-conforms", owner, out);
    }

    ptrs = section_pointers(image, "__objc_selrefs", &count);
    for (size_t i = 0; i < count; i++)
        if (in_image(image, ptrs[i]))
            list_add(out, "objc-selector\t%s", (const char *)ptrs[i]);
}

// MARK: - SwiftUI startup dependencies

#if defined(__x86_64__)
// Associated type descriptors and their relative strings live in __TEXT.
// Only follow references inside that segment, even for a truncated record.
static uintptr_t swift_relative(const uint8_t *field) {
    int32_t delta;
    memcpy(&delta, field, sizeof(delta));
    return (uintptr_t)field + delta;
}

// Symbolic references can contain embedded zero bytes. Only 0x02
// (indirect context) names a descriptor through a bound pointer slot.
// Query the slot by address without dereferencing an unresolved import.
static void report_body_imports(const perry_image *image, uintptr_t type, uintptr_t end,
                                const perry_import_record *records, size_t count, string_list *out) {
    while (type < end) {
        uint8_t kind = *(const uint8_t *)type++;
        if (!kind)
            return;
        if (kind >= 0x20)
            continue;
        size_t width = kind <= 0x17 ? 4 : sizeof(void *);
        if (width > end - type)
            return;
        const uint8_t *payload = (const uint8_t *)type;
        type += width;
        if (kind != 2)
            continue;
        uintptr_t slot = swift_relative(payload);
        const char *symbol = perry_bind_name_at((const void *)slot);
        if (!symbol)
            continue;
        for (size_t i = 0; i < count; i++) {
            const perry_import_record *r = &records[i];
            if (r->image == image && r->status != PERRY_IMPORT_RESOLVED && !strcmp(r->name, symbol)) {
                list_add(out, "swiftui-app-body-missing\t%s", symbol);
                break;
            }
        }
    }
}

static void report_app_body(const perry_image *image, const perry_import_record *records,
                            size_t record_count, string_list *out) {
    const section_t *section = perry_image_section(image, "__TEXT", "__swift5_assocty");
    if (!section)
        return;
    const perry_segment *text = NULL;
    for (uint32_t i = 0; i < image->segment_count; i++)
        if (strcmp(image->segments[i].name, "__TEXT") == 0)
            text = &image->segments[i];
    if (!text || !text->mapped || !(text->initprot & 1) || section->size > text->vmsize ||
        section->addr - text->vmaddr > text->vmsize - section->size)
        return;
    uintptr_t start = (uintptr_t)perry_image_vmaddr(image, text->vmaddr);
    uintptr_t end = start + text->vmsize;
    const uint8_t *p = perry_image_vmaddr(image, section->addr);
    const uint8_t *limit = p + section->size;
    static const char app[] = "$s7SwiftUI3AppP";
    while (limit - p >= 16) {
        // AssociatedTypeDescriptor: conforming type, protocol, count, stride.
        uintptr_t protocol = swift_relative(p + 4);
        uint32_t count, stride;
        memcpy(&count, p + 8, 4);
        memcpy(&stride, p + 12, 4);
        p += 16;
        if (stride < 8 || count > (size_t)(limit - p) / stride)
            return;
        const uint8_t *record = p;
        p += (size_t)count * stride;
        if (protocol < start || protocol >= end || end - protocol < sizeof(app) ||
            memcmp((const void *)protocol, app, sizeof(app)) != 0)
            continue;
        for (; record < p; record += stride) {
            uintptr_t name = swift_relative(record), type = swift_relative(record + 4);
            if (name < start || name >= end || end - name < sizeof("Body") ||
                memcmp((const void *)name, "Body", sizeof("Body")) != 0 || type < start)
                continue;
            report_body_imports(image, type, end, records, record_count, out);
        }
    }
}
#endif

// MARK: - Report

static const char *status_name(perry_import_status status) {
    switch (status) {
    case PERRY_IMPORT_RESOLVED: return "resolved";
    case PERRY_IMPORT_WEAK_MISSING: return "weak-missing";
    case PERRY_IMPORT_UNRESOLVED: return "unresolved";
    }
    return "?";
}

static const char *fixups_name(const perry_image *image) {
    return image->chained_fixups ? "chained" : image->dyld_info ? "dyld-info"
         : image->symtab && image->dysymtab ? "symbol-table" : "none";
}

typedef struct import_counts {
    size_t resolved, unresolved, weak;
} import_counts;

// Counts an image's imports, and lists the missing ones and the
// Objective-C classes among them.
static import_counts report_imports(const perry_image *image, const perry_import_record *records, size_t record_count,
                                    string_list *out) {
    import_counts counts = { 0 };
    for (size_t i = 0; i < record_count; i++) {
        const perry_import_record *r = &records[i];
        if (r->image != image)
            continue;
        switch (r->status) {
        case PERRY_IMPORT_RESOLVED: counts.resolved++; break;
        case PERRY_IMPORT_UNRESOLVED: counts.unresolved++; break;
        case PERRY_IMPORT_WEAK_MISSING: counts.weak++; break;
        }
        if (r->status != PERRY_IMPORT_RESOLVED)
            list_add(out, "%s\t%s\t%s", status_name(r->status), r->library, r->name);
        const char *cls = strip_prefix(r->name, "_OBJC_CLASS_$_");
        if (cls)
            list_add(out, "objc-class-referenced\t%s\t%s", cls, status_name(r->status));
    }
#if defined(__x86_64__)
    if (counts.unresolved || counts.weak)
        report_app_body(image, records, record_count, out);
#endif
    return counts;
}

void perry_print_report(perry_loader *loader) {
    size_t record_count;
    const perry_import_record *records = perry_import_records(&record_count);
    string_list lines = { 0 };

    for (perry_image *image = loader->images; image; image = image->next) {
        char minos[32], sdk[32];
        format_version(image->minos, minos, sizeof(minos));
        format_version(image->sdk, sdk, sizeof(sdk));
        printf("image\t%s\n", image->path);
        printf("base\t%p\n", (void *)image->base);
        printf("platform\t%s\t%s\tsdk %s\n", perry_platform_name(image->platform), minos, sdk);
        printf("encrypted\t%s\n", image->encrypted ? "yes" : "no");
        printf("fixups\t%s\n", fixups_name(image));
        for (uint32_t i = 0; i < image->dep_count; i++) {
            const perry_dependency *dep = &image->deps[i];
            const char *how = dep->provider ? dep->provider->path : dep->image ? dep->image->path
                            : dep->weak ? "missing (weak)" : "missing";
            printf("dependency\t%s\t%s\n", dep->install_name, how);
        }

        import_counts counts = report_imports(image, records, record_count, &lines);
        printf("imports\t%zu resolved\t%zu unresolved\t%zu weak-missing\n",
               counts.resolved, counts.unresolved, counts.weak);
        list_flush(&lines);
        report_objc(image, &lines);
        list_flush(&lines);
    }
}

// MARK: - JSON

// The length of the UTF-8 sequence at `s`, or 0 if there isn't a valid one.
static size_t utf8_length(const unsigned char *s) {
    size_t length = s[0] < 0x80 ? 1 : s[0] >= 0xc2 && s[0] < 0xe0 ? 2 : (s[0] & 0xf0) == 0xe0 ? 3
                  : s[0] >= 0xf0 && s[0] < 0xf5 ? 4 : 0;
    for (size_t i = 1; i < length; i++)
        if ((s[i] & 0xc0) != 0x80)
            return 0;
    // Overlong forms, surrogates, and past U+10FFFF.
    if ((s[0] == 0xe0 && s[1] < 0xa0) || (s[0] == 0xed && s[1] >= 0xa0) ||
        (s[0] == 0xf0 && s[1] < 0x90) || (s[0] == 0xf4 && s[1] >= 0x90))
        return 0;
    return length;
}

static void json_string(const char *string, size_t size) {
    const unsigned char *s = (const unsigned char *)string, *end = s + size;
    putchar('"');
    while (s < end) {
        size_t length = utf8_length(s);
        if (length == 0) {
            fputs("\\ufffd", stdout);
            s++;
            continue;
        }
        if (*s == '"' || *s == '\\')
            printf("\\%c", *s);
        else if (*s < 0x20)
            printf("\\u%04x", *s);
        else
            fwrite(s, 1, length, stdout);
        s += length;
    }
    putchar('"');
}

static void json_member(const char *name, const char *value) {
    printf(",\"%s\":", name);
    if (value)
        json_string(value, strlen(value));
    else
        fputs("null", stdout);
}

// Prints a list's lines by keyword, sorted and de-duplicated, and frees it:
// "objc-selector":["init",...], and where a line has several fields,
// "unresolved":[["/usr/lib/libSystem.B.dylib","_name"],...].
static void json_flush(string_list *list) {
    qsort(list->items, list->count, sizeof(char *), compare_strings);
    const char *keyword = NULL;
    size_t keyword_size = 0;
    for (size_t i = 0; i < list->count; i++) {
        const char *line = list->items[i];
        if (i > 0 && strcmp(line, list->items[i - 1]) == 0)
            continue;
        size_t size = strcspn(line, "\t");
        if (!keyword || size != keyword_size || strncmp(line, keyword, size) != 0) {
            printf("%s,\"%.*s\":[", keyword ? "]" : "", (int)size, line);
            keyword = line;
            keyword_size = size;
        } else {
            putchar(',');
        }
        const char *field = line + size + (line[size] == '\t');
        bool several = strchr(field, '\t') != NULL;
        if (several)
            putchar('[');
        for (;;) {
            size = strcspn(field, "\t");
            json_string(field, size);
            if (!field[size])
                break;
            putchar(',');
            field += size + 1;
        }
        if (several)
            putchar(']');
    }
    if (keyword)
        putchar(']');
    for (size_t i = 0; i < list->count; i++)
        free(list->items[i]);
    free(list->items);
    memset(list, 0, sizeof(*list));
}

void perry_print_report_json(perry_loader *loader, const char *bundle_path, const char *bundle_identifier) {
    size_t record_count;
    const perry_import_record *records = perry_import_records(&record_count);
    string_list lines = { 0 };

    fputs("{\"version\":1", stdout);
    json_member("bundle", bundle_path);
    json_member("identifier", bundle_identifier);
    fputs(",\"images\":[", stdout);
    for (perry_image *image = loader->images; image; image = image->next) {
        char minos[32], sdk[32];
        format_version(image->minos, minos, sizeof(minos));
        format_version(image->sdk, sdk, sizeof(sdk));
        fputs(image == loader->images ? "\n{\"path\":" : ",\n{\"path\":", stdout);
        json_string(image->path, strlen(image->path));
        json_member("platform", perry_platform_name(image->platform));
        json_member("minos", minos);
        json_member("sdk", sdk);
        printf(",\"encrypted\":%s", image->encrypted ? "true" : "false");
        json_member("fixups", fixups_name(image));
        fputs(",\"dependencies\":[", stdout);
        for (uint32_t i = 0; i < image->dep_count; i++) {
            const perry_dependency *dep = &image->deps[i];
            fputs(i ? ",{\"name\":" : "{\"name\":", stdout);
            json_string(dep->install_name, strlen(dep->install_name));
            json_member("path", dep->provider ? dep->provider->path : dep->image ? dep->image->path : NULL);
            printf(",\"weak\":%s}", dep->weak ? "true" : "false");
        }
        import_counts counts = report_imports(image, records, record_count, &lines);
        report_objc(image, &lines);
        printf("],\"imports\":{\"resolved\":%zu,\"unresolved\":%zu,\"weak-missing\":%zu}",
               counts.resolved, counts.unresolved, counts.weak);
        json_flush(&lines);
        putchar('}');
    }
    fputs("\n]}\n", stdout);
}
