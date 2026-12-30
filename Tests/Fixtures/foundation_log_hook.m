// Intel macOS, link Foundation. The callback may itself call NSLog.
#import <Foundation/Foundation.h>

typedef void (*LogFunction)(const char *, unsigned, signed char);
extern void _NSSetLogCStringFunction(LogFunction);
static int calls, valid;

static void capture(const char *bytes, unsigned length, signed char banner) {
    calls++;
    valid = banner && length == 4 && bytes[0] == 'O' && bytes[1] == 'W' &&
            (unsigned char)bytes[2] == 0xc3 && (unsigned char)bytes[3] == 0xa9;
    if (calls == 1) NSLog(@"nested");
    _NSSetLogCStringFunction(0);
}

int main(void) {
    _NSSetLogCStringFunction(capture);
    NSLog(@"OW%@", @"é");
    NSLog(@"restored");
    return calls == 1 && valid ? 0 : 1;
}
