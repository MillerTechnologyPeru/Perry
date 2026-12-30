// Run with at least one ICC file installed in a system or user profile directory.
extern id ColorSyncProfileCreate(id, void *);
extern id ColorSyncProfileCreateWithDisplayID(unsigned);
extern id ColorSyncProfileCreateWithName(id);
extern id ColorSyncProfileCreateWithURL(id, void *);
extern id ColorSyncProfileCopyDescriptionString(id);
extern id ColorSyncProfileCopyHeader(id);
extern void ColorSyncIterateInstalledProfiles(_Bool (*)(id, void *), unsigned *, void *, void *);
extern id kColorSyncProfileURL, kColorSyncProfileHeader, kColorSyncProfileDescription, kColorSyncSRGBProfile;
extern void CFRelease(id);
extern id CFDataCreate(void *, const unsigned char *, long);
extern unsigned char CFEqual(id, id);
@interface NSObject
- (id)objectForKey:(id)key;
- (unsigned long)length;
- (const unsigned char *)bytes;
@end

static int visits;
static _Bool visit(id info, void *context) {
    visits++;
    id profile = ColorSyncProfileCreateWithURL([info objectForKey:kColorSyncProfileURL], 0);
    if (!profile) return 0;
    id name = ColorSyncProfileCopyDescriptionString(profile);
    id header = ColorSyncProfileCopyHeader(profile);
    *(int *)context = name && header && [header length] == 128
        && CFEqual(name, [info objectForKey:kColorSyncProfileDescription])
        && CFEqual(header, [info objectForKey:kColorSyncProfileHeader]);
    if (header) CFRelease(header);
    if (name) CFRelease(name);
    CFRelease(profile);
    return 0;
}

static int check(unsigned char *bytes, id expected) {
    id data = CFDataCreate(0, bytes, 176);
    id profile = ColorSyncProfileCreate(data, 0);
    CFRelease(data);
    if (!profile) return 0;
    id name = ColorSyncProfileCopyDescriptionString(profile);
    id header = ColorSyncProfileCopyHeader(profile);
    int ok = header && [header length] == 128 && *(const unsigned *)[header bytes] == 176
        && (expected ? name && CFEqual(name, expected) : !name);
    if (header) CFRelease(header);
    if (name) CFRelease(name);
    CFRelease(profile);
    return ok;
}

int main(void) {
    unsigned char bytes[176] = {
        [3]=176, [16]='R','G','B',' ', [36]='a','c','s','p', [131]=1,
        [132]='d','e','s','c', [139]=144, [143]=32,
        [144]='d','e','s','c', [155]=5, [156]='T','e','s','t',0
    };
    if (!check(bytes, @"Test")) return 1;
    bytes[155] = 64;
    if (!check(bytes, 0)) return 2;
    bytes[144]='m'; bytes[145]='l'; bytes[146]='u';
    bytes[155]=1; bytes[156]=bytes[157]=bytes[158]=0; bytes[159]=12; bytes[160]='e'; bytes[161]='n';
    bytes[167]=4; bytes[171]=28; bytes[173]='A'; bytes[175]=0xe9;
    if (!check(bytes, @"Aé")) return 3;
    bytes[171]=31;
    if (!check(bytes, 0)) return 4;
    id display = ColorSyncProfileCreateWithDisplayID(0);
    id named = ColorSyncProfileCreateWithName(kColorSyncSRGBProfile);
    if (!display || !named) return 5;
    id a = ColorSyncProfileCopyDescriptionString(display);
    id b = ColorSyncProfileCopyDescriptionString(named);
    if (!a || !b || !CFEqual(a, b)) return 6;
    CFRelease(a); CFRelease(b); CFRelease(display); CFRelease(named);
    unsigned seed = 0;
    int ok = 0;
    ColorSyncIterateInstalledProfiles(visit, &seed, &ok, 0);
    if (!ok || visits != 1 || !seed) return 7;
    ColorSyncIterateInstalledProfiles(visit, &seed, &ok, 0);
    return visits == 1 ? 0 : 8;
}
