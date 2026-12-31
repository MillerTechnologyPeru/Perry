// Intel Electron collects save panel extensions in an ordered set.
#import <Foundation/Foundation.h>

@interface NSArray (FileFilters)
- (NSArray *)allObjects;
@end

int main(void) {
    NSMutableOrderedSet *types = [NSMutableOrderedSet orderedSetWithCapacity:3];
    [types addObject:@"txt"];
    [types addObject:@"md"];
    [types addObject:@"txt"];
    NSArray *filters = [[types array] allObjects];
    if ([filters count] != 2 || ![[filters objectAtIndex:0] isEqual:@"txt"] ||
        ![[filters objectAtIndex:1] isEqual:@"md"]) return 1;
    NSMutableArray *mutable = [filters mutableCopy];
    [mutable addObject:@"txt"];
    NSArray *snapshot = [mutable allObjects];
    [mutable addObject:@"html"];
    if ([snapshot count] != 3 || ![[snapshot objectAtIndex:2] isEqual:@"txt"]) return 2;
    return 0;
}
