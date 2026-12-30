// Intel macOS. .NET's NSFastEnumerator reads the mutation counter after
// the first fetch, including when a scene has no pending user activities.
#import <Foundation/Foundation.h>

int main(void) {
    @autoreleasepool {
        NSMutableSet *activities = [NSMutableSet set];
        NSFastEnumerationState state = {0};
        id __unsafe_unretained items[1];
        if ([activities countByEnumeratingWithState:&state objects:items count:1]) return 1;
        if (!state.mutationsPtr) return 2;
        unsigned long *counter = state.mutationsPtr;
        unsigned long initial = *counter;
        [activities addObject:@"activity"];
        if (*counter == initial) return 3;

        NSFastEnumerationState next = {0};
        if ([activities countByEnumeratingWithState:&next objects:items count:1] != 1) return 4;
        if (next.mutationsPtr != counter || !next.itemsPtr || !next.itemsPtr[0]) return 5;
        if ([activities countByEnumeratingWithState:&next objects:items count:1]) return 6;
    }
    return 0;
}
