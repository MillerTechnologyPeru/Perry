#import <Foundation/Foundation.h>
#import <assert.h>

int main(void) {
    @autoreleasepool {
        NSUInteger indexes[] = {1, 4, 4294967297UL};
        NSIndexPath *path = [NSIndexPath indexPathWithIndexes:indexes length:3];
        assert(path.length == 3 && [path indexAtPosition:2] == indexes[2]);
        assert([path indexAtPosition:3] == NSNotFound);
        assert([path compare:[path indexPathByRemovingLastIndex]] == NSOrderedDescending);
        assert([[path indexPathByAddingIndex:8] length] == 4);
        NSUInteger output[2] = {0};
        [path getIndexes:output range:NSMakeRange(1, 2)];
        assert(output[0] == indexes[1] && output[1] == indexes[2]);
        NSError *error = nil;
        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:path requiringSecureCoding:YES error:&error];
        assert(archive && !error);
        NSIndexPath *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:NSIndexPath.class fromData:archive error:&error];
        assert(decoded && [decoded isEqual:path]);
        NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:@"00112233-4455-6677-8899-AABBCCDDEEFF"];
        assert(uuid && [uuid.UUIDString isEqualToString:@"00112233-4455-6677-8899-AABBCCDDEEFF"]);
        NSUUID *zero = [[NSUUID alloc] initWithUUIDBytes:NULL];
        assert([zero.UUIDString isEqualToString:@"00000000-0000-0000-0000-000000000000"]);
        assert([zero compare:uuid] == NSOrderedAscending);
        puts("Foundation core objects ABI OK");
    }
}
