#import <Foundation/Foundation.h>
#include <assert.h>
#include <limits.h>
#include <math.h>
#include <string.h>

int main(void) {
    @autoreleasepool {
        struct Pair { char tag; double payload; };
        struct Pair pair = {7, 1.25}, restored = {0};
        NSValue *boxed = [NSValue valueWithBytes:&pair objCType:@encode(struct Pair)];
        [boxed getValue:&restored size:sizeof(restored)];
        assert(restored.tag == pair.tag && restored.payload == pair.payload);
        assert([boxed isEqualToValue:[NSValue valueWithBytes:&pair objCType:@encode(struct Pair)]]);
        NSUInteger size = 0, alignment = 0;
        const char *encoding = "@?<v@?i>q";
        const char *end = NSGetSizeAndAlignment(encoding, &size, &alignment);
        assert(size == sizeof(void *) && alignment == _Alignof(void *) && *end == 'q');
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:"v24@0:8@?<v@?>16"];
        assert(signature.numberOfArguments == 3);
        NSNumber *character = [NSNumber numberWithChar:-7];
        NSNumber *shortNumber = [NSNumber numberWithShort:-7];
        assert(strcmp(character.objCType, "c") == 0 && strcmp(shortNumber.objCType, "s") == 0);
        assert([character isEqual:shortNumber] && character.hash == shortNumber.hash);
        char small = 0;
        [character getValue:&small size:sizeof(small)];
        assert(small == -7);
        NSNumber *large = [NSNumber numberWithUnsignedLongLong:ULLONG_MAX];
        assert(large.unsignedLongLongValue == ULLONG_MAX && large.doubleValue > (double)LLONG_MAX);
        assert([large compare:character] == NSOrderedDescending);
        NSNumber *single = [NSNumber numberWithFloat:0.1f];
        float value = 0;
        [single getValue:&value size:sizeof(value)];
        assert(value == 0.1f && strcmp(single.objCType, "f") == 0);
        assert([single.stringValue isEqualToString:@"0.1"]);
        assert([[NSNumber numberWithDouble:NAN] compare:character] == NSOrderedDescending);
#if defined(__arm64__)
        // Out-of-range conversion saturates on arm64 but wraps on x86_64.
        assert([[NSNumber numberWithDouble:INFINITY] longLongValue] == LLONG_MAX);
#endif
        puts("Foundation numeric and boxed value ABI OK");
    }
}
