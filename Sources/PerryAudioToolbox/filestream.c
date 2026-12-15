// Incremental audio file parsing through Media.

#include "PerryAudioToolbox.h"

typedef void (*property_proc)(void *, void *, uint32_t, uint32_t *);
typedef void (*packets_proc)(void *, uint32_t, uint32_t, const void *, void *);

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
extern OSStatus perry_media_stream_open(void *, property_proc, packets_proc, uint32_t, void **);
extern OSStatus perry_media_stream_parse(void *, uint32_t, const void *, uint32_t);
extern OSStatus perry_media_stream_seek(void *, int64_t, int64_t *, uint32_t *);
extern OSStatus perry_media_stream_info(void *, uint32_t, uint32_t *, uint8_t *);
extern OSStatus perry_media_stream_get(void *, uint32_t, uint32_t *, void *);
extern OSStatus perry_media_stream_set(void *, uint32_t, uint32_t, const void *);
extern OSStatus perry_media_stream_close(void *);
#define STREAM_CALL(call) return (call)
#else
#define STREAM_CALL(call) return -4
#endif

OSStatus darwin_AudioFileStreamOpen(void *user, property_proc property, packets_proc packets, uint32_t hint, void **out)
    DARWIN_SYMBOL(AudioFileStreamOpen);
OSStatus darwin_AudioFileStreamOpen(void *user, property_proc property, packets_proc packets, uint32_t hint, void **out) {
    STREAM_CALL(perry_media_stream_open(user, property, packets, hint, out));
}

OSStatus darwin_AudioFileStreamParseBytes(void *stream, uint32_t size, const void *data, uint32_t flags)
    DARWIN_SYMBOL(AudioFileStreamParseBytes);
OSStatus darwin_AudioFileStreamParseBytes(void *stream, uint32_t size, const void *data, uint32_t flags) {
    STREAM_CALL(perry_media_stream_parse(stream, size, data, flags));
}

OSStatus darwin_AudioFileStreamSeek(void *stream, int64_t packet, int64_t *offset, uint32_t *flags)
    DARWIN_SYMBOL(AudioFileStreamSeek);
OSStatus darwin_AudioFileStreamSeek(void *stream, int64_t packet, int64_t *offset, uint32_t *flags) {
    STREAM_CALL(perry_media_stream_seek(stream, packet, offset, flags));
}

OSStatus darwin_AudioFileStreamGetPropertyInfo(void *stream, uint32_t id, uint32_t *size, uint8_t *writable)
    DARWIN_SYMBOL(AudioFileStreamGetPropertyInfo);
OSStatus darwin_AudioFileStreamGetPropertyInfo(void *stream, uint32_t id, uint32_t *size, uint8_t *writable) {
    STREAM_CALL(perry_media_stream_info(stream, id, size, writable));
}

OSStatus darwin_AudioFileStreamGetProperty(void *stream, uint32_t id, uint32_t *size, void *data)
    DARWIN_SYMBOL(AudioFileStreamGetProperty);
OSStatus darwin_AudioFileStreamGetProperty(void *stream, uint32_t id, uint32_t *size, void *data) {
    STREAM_CALL(perry_media_stream_get(stream, id, size, data));
}

OSStatus darwin_AudioFileStreamSetProperty(void *stream, uint32_t id, uint32_t size, const void *data)
    DARWIN_SYMBOL(AudioFileStreamSetProperty);
OSStatus darwin_AudioFileStreamSetProperty(void *stream, uint32_t id, uint32_t size, const void *data) {
    STREAM_CALL(perry_media_stream_set(stream, id, size, data));
}

OSStatus darwin_AudioFileStreamClose(void *stream) DARWIN_SYMBOL(AudioFileStreamClose);
OSStatus darwin_AudioFileStreamClose(void *stream) {
    STREAM_CALL(perry_media_stream_close(stream));
}
