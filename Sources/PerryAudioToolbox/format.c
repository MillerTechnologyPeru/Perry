// AudioFormat: what AudioToolbox knows about a format, answered for the
// formats this provider reads: linear PCM, IMA4, AAC, MP3 and Apple
// Lossless. A format's name, its bit rates and sample rates are not here.

#include "PerryAudioToolbox.h"

#include <string.h>

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)

extern OSStatus perry_media_audio_format_get_property_info(uint32_t, uint32_t, const void *, uint32_t *);
extern OSStatus perry_media_audio_format_get_property(uint32_t, uint32_t, const void *, uint32_t *, void *);

OSStatus darwin_AudioFormatGetPropertyInfo(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size)
    DARWIN_SYMBOL(AudioFormatGetPropertyInfo);
OSStatus darwin_AudioFormatGetPropertyInfo(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size) {
    return perry_media_audio_format_get_property_info(property, specifier_size, specifier, size);
}

OSStatus darwin_AudioFormatGetProperty(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size, void *value)
    DARWIN_SYMBOL(AudioFormatGetProperty);
OSStatus darwin_AudioFormatGetProperty(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size, void *value) {
    return perry_media_audio_format_get_property(property, specifier_size, specifier, size, value);
}

#else

#define kAudioFormatProperty_FormatInfo FOURCC('f', 'm', 't', 'i')
#define kAudioFormatProperty_FormatIsVBR FOURCC('f', 'v', 'b', 'r')
#define kAudioFormatProperty_FormatIsExternallyFramed FOURCC('f', 'e', 'x', 'f')
#define kAudioFormatProperty_EncodeFormatIDs FOURCC('a', 'c', 'o', 'f')
#define kAudioFormatProperty_DecodeFormatIDs FOURCC('a', 'c', 'i', 'f')
#define kAudioFormatUnsupportedPropertyError FOURCC('p', 'r', 'o', 'p')
#define kAudioFormatBadPropertySizeError FOURCC('!', 's', 'i', 'z')
#define kAudioFormatUnknownFormatError FOURCC('f', 'm', 't', '?')
#define kAudioFormatAppleLossless FOURCC('a', 'l', 'a', 'c')

/// What can be made from linear PCM, as converters here produce it.
static const uint32_t encodable[] = { kAudioFormatLinearPCM };
/// What can be read.
static const uint32_t decodable[] = { kAudioFormatMPEG4AAC, kAudioFormatMPEGLayer3, kAudioFormatAppleLossless, kAudioFormatAppleIMA4,
                                      kAudioFormatLinearPCM };

static bool known(uint32_t id) {
    return id == kAudioFormatLinearPCM || id == kAudioFormatAppleIMA4 || id == kAudioFormatMPEG4AAC || id == kAudioFormatMPEGLayer3 ||
           id == kAudioFormatAppleLossless;
}

/// The format a specifier names: a whole description, or just its ID.
static bool specified(uint32_t size, const void *specifier, AudioStreamBasicDescription *out) {
    memset(out, 0, sizeof *out);
    if (specifier && size >= sizeof *out) {
        memcpy(out, specifier, sizeof *out);
        return true;
    }
    if (specifier && size == sizeof(uint32_t)) {
        memcpy(&out->mFormatID, specifier, sizeof(uint32_t));
        return true;
    }
    return false;
}

static bool variable(uint32_t id) {
    return id == kAudioFormatMPEG4AAC || id == kAudioFormatMPEGLayer3 || id == kAudioFormatAppleLossless;
}

/// Fills in what the format fixes: packet sizes and lengths, and the
/// channels of AAC.
static void complete(AudioStreamBasicDescription *f) {
    switch (f->mFormatID) {
    case kAudioFormatLinearPCM:
        f->mFramesPerPacket = 1;
        if (f->mChannelsPerFrame && f->mBitsPerChannel && (f->mFormatFlags & kAudioFormatFlagIsPacked)) {
            f->mBytesPerFrame = f->mBytesPerPacket = (f->mBitsPerChannel + 7) / 8 * f->mChannelsPerFrame;
        }
        break;
    case kAudioFormatAppleIMA4:
        f->mFramesPerPacket = 64;
        if (f->mChannelsPerFrame) f->mBytesPerPacket = 34 * f->mChannelsPerFrame;
        break;
    case kAudioFormatMPEG4AAC:
        f->mFramesPerPacket = 1024;
        if (!f->mChannelsPerFrame) f->mChannelsPerFrame = 1;
        break;
    case kAudioFormatMPEGLayer3: f->mFramesPerPacket = 1152; break;
    case kAudioFormatAppleLossless: f->mFramesPerPacket = 4096; break;
    default: break;
    }
}

static OSStatus size_of(uint32_t property, uint32_t *size) {
    switch (property) {
    case kAudioFormatProperty_FormatInfo: *size = sizeof(AudioStreamBasicDescription); return 0;
    case kAudioFormatProperty_FormatIsVBR:
    case kAudioFormatProperty_FormatIsExternallyFramed: *size = sizeof(uint32_t); return 0;
    case kAudioFormatProperty_EncodeFormatIDs: *size = sizeof encodable; return 0;
    case kAudioFormatProperty_DecodeFormatIDs: *size = sizeof decodable; return 0;
    default: return kAudioFormatUnsupportedPropertyError;
    }
}

OSStatus darwin_AudioFormatGetPropertyInfo(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size)
    DARWIN_SYMBOL(AudioFormatGetPropertyInfo);
OSStatus darwin_AudioFormatGetPropertyInfo(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size) {
    (void)specifier_size;
    (void)specifier;
    uint32_t unused;
    return size_of(property, size ? size : &unused);
}

OSStatus darwin_AudioFormatGetProperty(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size, void *value)
    DARWIN_SYMBOL(AudioFormatGetProperty);
OSStatus darwin_AudioFormatGetProperty(uint32_t property, uint32_t specifier_size, const void *specifier, uint32_t *size, void *value) {
    uint32_t needed;
    OSStatus status = size_of(property, &needed);
    if (status) return status;
    if (!size || !value) return kAudio_ParamError;
    if (*size < needed) return kAudioFormatBadPropertySizeError;
    switch (property) {
    case kAudioFormatProperty_EncodeFormatIDs: memcpy(value, encodable, needed); break;
    case kAudioFormatProperty_DecodeFormatIDs: memcpy(value, decodable, needed); break;
    case kAudioFormatProperty_FormatInfo: {
        // The description in the value is the one asked about, completed.
        AudioStreamBasicDescription *f = value;
        complete(f);
        break;
    }
    default: {
        AudioStreamBasicDescription f;
        if (!specified(specifier_size, specifier, &f)) return kAudio_ParamError;
        if (!known(f.mFormatID)) return kAudioFormatUnknownFormatError;
        // Neither is true of what arrives as packets of fixed size.
        *(uint32_t *)value = variable(f.mFormatID);
        break;
    }
    }
    *size = needed;
    return 0;
}

#endif
