// Private ABI between the C AudioUnit provider and Media's Swift adapter.
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
extern void *perry_media_register(const void *, const char *, uint32_t, void *(*)(const void *));
extern uint8_t perry_media_unit_can_do(void *, int16_t);
extern OSStatus perry_media_registered_new(void *, void *, void **);
extern OSStatus perry_media_schedule(void *, const void *, uint32_t);
extern OSStatus perry_media_process(void *, uint32_t *, const AudioTimeStamp *, uint32_t, uint32_t,
                                    const AudioBufferList **, uint32_t, void *);
extern OSStatus perry_media_unit_new(const void *, void *, void **);
extern OSStatus perry_media_unit_dispose(void *);
extern OSStatus perry_media_unit_call(void *, uint32_t, uint32_t, uint32_t, uint32_t, void *, void *);
extern OSStatus perry_media_unit_callback(void *, uint32_t, render_callback, void *);
extern OSStatus perry_media_unit_render(void *, uint32_t *, const AudioTimeStamp *, uint32_t, uint32_t, AudioBufferList *);
extern OSStatus perry_media_unit_hook(void *, uint32_t, uint32_t, void *, void *, uint8_t);
extern OSStatus perry_media_unit_remove_listeners(void *, uint32_t, void *);
enum { MEDIA_INIT, MEDIA_UNINIT, MEDIA_RESET, MEDIA_START, MEDIA_STOP, MEDIA_GET, MEDIA_INFO, MEDIA_SET, MEDIA_GET_PARAM, MEDIA_SET_PARAM };
static OSStatus media_call(void *native, uint32_t op, uint32_t a, uint32_t b, uint32_t c, void *data, void *extra) {
    return perry_media_unit_call(native, op, a, b, c, data, extra);
}
#endif
