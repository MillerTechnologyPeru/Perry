// A registered AudioFileComponent receives its own storage as the first
// argument. All other arguments remain in the guest ABI.
#include "PerryAudioToolbox.h"

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
extern void *perry_unit_native(void *);
extern void *perry_media_file_method(void *, int16_t, void **);

typedef OSStatus (*read_proc)(void *, int64_t, uint32_t, void *, uint32_t *);
typedef OSStatus (*write_proc)(void *, int64_t, uint32_t, const void *, uint32_t *);
typedef int64_t (*size_proc)(void *);
typedef OSStatus (*resize_proc)(void *, int64_t);

#define FILE_METHOD(name, selector, signature, args)                          \
    OSStatus darwin_##name signature DARWIN_SYMBOL(name);                     \
    OSStatus darwin_##name signature {                                        \
        void *native = perry_unit_native(component), *storage = NULL;         \
        if (!native) return kAudio_ParamError;                                \
        typedef OSStatus (*method) signature;                                 \
        method call = (method)perry_media_file_method(native, selector, &storage); \
        return call ? call args : -4;                                         \
    }

FILE_METHOD(AudioFileComponentCreate, 1,
    (void *component, const void *parent, void *name, const AudioStreamBasicDescription *format, uint32_t flags, void *file),
    (storage, parent, name, format, flags, file))
FILE_METHOD(AudioFileComponentOpenFile, 2,
    (void *component, const void *file, int8_t permissions, int16_t number),
    (storage, file, permissions, number))
FILE_METHOD(AudioFileComponentInitialize, 3,
    (void *component, const void *file, const AudioStreamBasicDescription *format, uint32_t flags),
    (storage, file, format, flags))
FILE_METHOD(AudioFileComponentOpenWithCallbacks, 4,
    (void *component, void *user, read_proc read, write_proc write, size_proc size, resize_proc resize),
    (storage, user, read, write, size, resize))
FILE_METHOD(AudioFileComponentInitializeWithCallbacks, 5,
    (void *component, void *user, read_proc read, write_proc write, size_proc size, resize_proc resize,
     uint32_t type, const AudioStreamBasicDescription *format, uint32_t flags),
    (storage, user, read, write, size, resize, type, format, flags))
FILE_METHOD(AudioFileComponentCloseFile, 6, (void *component), (storage))
FILE_METHOD(AudioFileComponentOptimize, 7, (void *component), (storage))
FILE_METHOD(AudioFileComponentReadBytes, 8,
    (void *component, uint8_t cache, int64_t offset, uint32_t *size, void *bytes),
    (storage, cache, offset, size, bytes))
FILE_METHOD(AudioFileComponentWriteBytes, 9,
    (void *component, uint8_t cache, int64_t offset, uint32_t *size, const void *bytes),
    (storage, cache, offset, size, bytes))
FILE_METHOD(AudioFileComponentReadPackets, 10,
    (void *component, uint8_t cache, uint32_t *size, AudioStreamPacketDescription *info, int64_t offset,
     uint32_t *packets, void *data), (storage, cache, size, info, offset, packets, data))
FILE_METHOD(AudioFileComponentWritePackets, 11,
    (void *component, uint8_t cache, uint32_t size, const AudioStreamPacketDescription *info, int64_t offset,
     uint32_t *packets, const void *data), (storage, cache, size, info, offset, packets, data))
FILE_METHOD(AudioFileComponentGetPropertyInfo, 12,
    (void *component, uint32_t id, uint32_t *size, uint32_t *writable), (storage, id, size, writable))
FILE_METHOD(AudioFileComponentGetProperty, 13,
    (void *component, uint32_t id, uint32_t *size, void *data), (storage, id, size, data))
FILE_METHOD(AudioFileComponentSetProperty, 14,
    (void *component, uint32_t id, uint32_t size, const void *data), (storage, id, size, data))
FILE_METHOD(AudioFileComponentExtensionIsThisFormat, 15,
    (void *component, void *extension, uint32_t *result), (storage, extension, result))
FILE_METHOD(AudioFileComponentFileIsThisFormat, 16,
    (void *component, int16_t number, uint32_t *result), (storage, number, result))
FILE_METHOD(AudioFileComponentDataIsThisFormat, 17,
    (void *component, void *user, read_proc read, write_proc write, size_proc size, resize_proc resize, uint32_t *result),
    (storage, user, read, write, size, resize, result))
FILE_METHOD(AudioFileComponentGetGlobalInfoSize, 18,
    (void *component, uint32_t id, uint32_t length, const void *spec, uint32_t *size), (storage, id, length, spec, size))
FILE_METHOD(AudioFileComponentGetGlobalInfo, 19,
    (void *component, uint32_t id, uint32_t length, const void *spec, uint32_t *size, void *data),
    (storage, id, length, spec, size, data))
FILE_METHOD(AudioFileComponentCountUserData, 20,
    (void *component, uint32_t id, uint32_t *count), (storage, id, count))
FILE_METHOD(AudioFileComponentGetUserDataSize, 21,
    (void *component, uint32_t id, uint32_t index, uint32_t *size), (storage, id, index, size))
FILE_METHOD(AudioFileComponentGetUserData, 22,
    (void *component, uint32_t id, uint32_t index, uint32_t *size, void *data), (storage, id, index, size, data))
FILE_METHOD(AudioFileComponentSetUserData, 23,
    (void *component, uint32_t id, uint32_t index, uint32_t size, const void *data), (storage, id, index, size, data))
FILE_METHOD(AudioFileComponentRemoveUserData, 24,
    (void *component, uint32_t id, uint32_t index), (storage, id, index))
FILE_METHOD(AudioFileComponentCreateURL, 25,
    (void *component, void *url, const AudioStreamBasicDescription *format, uint32_t flags), (storage, url, format, flags))
FILE_METHOD(AudioFileComponentOpenURL, 26,
    (void *component, void *url, int8_t permissions, int descriptor), (storage, url, permissions, descriptor))
FILE_METHOD(AudioFileComponentFileDataIsThisFormat, 27,
    (void *component, uint32_t size, const void *data, uint32_t *result), (storage, size, data, result))
FILE_METHOD(AudioFileComponentReadPacketData, 28,
    (void *component, uint8_t cache, uint32_t *size, AudioStreamPacketDescription *info, int64_t offset,
     uint32_t *packets, void *data), (storage, cache, size, info, offset, packets, data))
FILE_METHOD(AudioFileComponentGetUserDataSize64, 29,
    (void *component, uint32_t id, uint32_t index, uint64_t *size), (storage, id, index, size))
FILE_METHOD(AudioFileComponentGetUserDataAtOffset, 30,
    (void *component, uint32_t id, uint32_t index, int64_t offset, uint32_t *size, void *data),
    (storage, id, index, offset, size, data))
#endif
