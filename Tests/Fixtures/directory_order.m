// Run with a directory containing exactly the six names below. Create the
// longer names first to exercise clients that take the first prefix match.
@interface NSString
+ (id)stringWithUTF8String:(const char *)bytes;
- (signed char)isEqualToString:(NSString *)other;
@end
@interface NSArray
- (unsigned long)count;
- (NSString *)objectAtIndex:(unsigned long)index;
@end
@interface NSFileManager
+ (id)defaultManager;
- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(id *)error;
@end

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    @autoreleasepool {
        NSString *path = [NSString stringWithUTF8String:argv[1]];
        NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:0];
        NSString *expected[] = {@"font.raw", @"font_small.raw", @"player1.raw",
                                @"player1_flash.raw", @"tile.raw", @"tile2.raw"};
        if ([names count] != 6) return 2;
        for (unsigned i = 0; i < 6; ++i)
            if (![[names objectAtIndex:i] isEqualToString:expected[i]]) return 3;
    }
    return 0;
}
