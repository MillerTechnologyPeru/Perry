// Intel Mac clients reading the Window Server and Script Manager records.
typedef unsigned int UInt32;
typedef unsigned char UInt8;
extern UInt32 CGMainDisplayID(void);
extern int CGSGetCurrentDisplayMode(UInt32, int *);
extern int CGSGetNumberOfDisplayModes(UInt32, int *);
extern int CGSGetDisplayModeDescriptionOfLength(UInt32, int, void *, int);
extern long GetScriptManagerVariable(short);
extern int puts(const char *);

#pragma pack(push, 2)
struct Task {
    void *link;
    short type;
    void (*callback)(void *);
    int count, wake, reserved;
};
#pragma pack(pop)
extern short InsXTime(struct Task *);
extern short PrimeTime(struct Task *, int);
extern short RmvTime(struct Task *);
extern int usleep(unsigned int);
static _Atomic int fired;
static struct Task task;

static void callback(void *record) {
    if (record == &task)
        fired = 1;
}

static UInt8 character(const UInt8 *resource, UInt8 flags, UInt8 key) {
    return resource[260 + 128 * resource[2 + flags] + key];
}

int main(void) {
    UInt32 display = CGMainDisplayID();
    int mode = -1, count = 0;
    if (CGSGetCurrentDisplayMode(display, &mode) || CGSGetNumberOfDisplayModes(display, &count)
        || mode < 0 || mode >= count)
        return 1;
    struct {
        UInt32 index, flags, width, height, depth;
        UInt8 reserved[188];
        float scale;
        UInt32 guard;
    } description;
    description.guard = 12345;
    if (!CGSGetDisplayModeDescriptionOfLength(display, count, &description, 212)
        || !CGSGetDisplayModeDescriptionOfLength(display, mode, &description, 211)
        || CGSGetDisplayModeDescriptionOfLength(display, mode, &description, 212)
        || description.index != (UInt32)mode || !description.width || !description.height
        || !(description.scale > 0) || description.guard != 12345)
        return 2;
    puts("PASS legacy display mode and buffer bounds");

    const UInt8 *keys = (const UInt8 *)GetScriptManagerVariable(38);
    if (!keys || keys != (const UInt8 *)GetScriptManagerVariable(38)
        || character(keys, 0, 0) != 'a' || character(keys, 2, 0) != 'A'
        || character(keys, 4, 0) != 'A' || character(keys, 4, 18) != '1'
        || character(keys, 2, 18) != '!')
        return 3;
    puts("PASS plain, Shift and Caps Lock keyboard tables");
    task.callback = callback;
    if (InsXTime(&task) || PrimeTime(&task, 10))
        return 4;
    for (int i = 0; i < 200 && !fired; ++i)
        usleep(10000);
    if (RmvTime(&task) || !fired)
        return 5;
    puts("PASS CoreServices extended timer callback");
    return 0;
}
