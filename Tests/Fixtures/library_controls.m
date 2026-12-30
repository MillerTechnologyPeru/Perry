// Intel macOS. Link AppKit and MediaPlayer and run on a private display.
#import <AppKit/AppKit.h>
#import <MediaPlayer/MediaPlayer.h>

static NSTreeNode *append(NSTreeNode *parent, NSString *title) {
    NSTreeNode *node = [NSTreeNode treeNodeWithRepresentedObject:title];
    [[parent mutableChildNodes] addObject:node];
    return node;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 80, 60)];
        view.preparedContentRect = NSMakeRect(3, 5, 40, 25);
        if (view.preparedContentRect.origin.y != 5) return 1;
        [view prepareContentInRect:NSMakeRect(0, 0, 80, 60)];
        if (view.preparedContentRect.size.width != 80) return 2;

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 80, 60)
            styleMask:0 backing:NSBackingStoreBuffered defer:YES];
        NSMutableDictionary *overrides = [NSMutableDictionary dictionary];
        [overrides setObject:[NSNull null] forKey:@"alphaValue"];
        window.animations = overrides;
        [overrides removeAllObjects];
        if ([window.animations objectForKey:@"alphaValue"] != [NSNull null]) return 3;

        NSTreeNode *root = [NSTreeNode treeNodeWithRepresentedObject:@"Root"];
        NSTreeNode *b = append(root, @"B"), *a = append(root, @"A");
        NSTreeNode *y = append(b, @"Y"), *x = append(b, @"X");
        NSArray *sort = @[[NSSortDescriptor sortDescriptorWithKey:@"representedObject" ascending:YES]];
        [root sortWithSortDescriptors:sort recursively:NO];
        if (root.childNodes.firstObject != a || b.childNodes.firstObject != y) return 4;
        [root sortWithSortDescriptors:sort recursively:YES];
        if (b.childNodes.firstObject != x || x.parentNode != b || b.parentNode != root) return 5;

        MPRemoteCommandCenter *center = [MPRemoteCommandCenter sharedCommandCenter];
        center.ratingCommand.minimumRating = 0.5f;
        center.ratingCommand.maximumRating = 10;
        center.changeRepeatModeCommand.currentRepeatType = MPRepeatTypeOne;
        center.changeShuffleModeCommand.currentShuffleType = MPShuffleTypeAlbums;
        if (center.ratingCommand.minimumRating != 0.5f || center.ratingCommand.maximumRating != 10) return 6;
        if (center.changeRepeatModeCommand.currentRepeatType != MPRepeatTypeOne ||
            center.changeShuffleModeCommand.currentShuffleType != MPShuffleTypeAlbums) return 7;
    }
    return 0;
}
