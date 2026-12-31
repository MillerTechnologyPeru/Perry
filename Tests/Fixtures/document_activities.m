#import <AppKit/AppKit.h>

extern void *_Block_copy(const void *);
extern void _Block_release(const void *);

static void (^completeFirst)(void);
static int order;

int main(void) {
    [NSApplication sharedApplication];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 80)];
    [view breakUndoCoalescing];
    if ([view isCoalescingUndo]) return 9;

    NSDocument *document = [NSDocument new];
    [document performActivityWithSynchronousWaiting:YES usingBlock:^(void (^done)(void)) {
        order = 1;
        completeFirst = _Block_copy(done);
    }];
    if (order != 1) return 1;

    [document performActivityWithSynchronousWaiting:NO usingBlock:^(void (^done)(void)) {
        order = order * 10 + 2;
        done();
    }];
    [document performActivityWithSynchronousWaiting:NO usingBlock:^(void (^done)(void)) {
        order = order * 10 + 3;
        done();
    }];
    if (order != 1) return 2;

    [[NSDocument new] performActivityWithSynchronousWaiting:YES usingBlock:^(void (^done)(void)) {
        order = order * 10 + 4;
        done();
    }];
    if (order != 14) return 3;
    completeFirst();
    _Block_release(completeFirst);
    if (order != 1423) return 4;

    [document performActivityWithSynchronousWaiting:YES usingBlock:^(void (^done)(void)) {
        order = order * 10 + 5;
        done();
    }];
    if (order != 14235) return 5;
    [document performAsynchronousFileAccessUsingBlock:^(void (^done)(void)) {
        completeFirst = _Block_copy(done);
    }];
    [document performAsynchronousFileAccessUsingBlock:^(void (^done)(void)) {
        order = 10;
        done();
    }];
    if (order != 14235) return 10;
    completeFirst();
    _Block_release(completeFirst);
    if (order != 10) return 11;

    [document performSynchronousFileAccessUsingBlock:^{
        [document performSynchronousFileAccessUsingBlock:^{ order = 6; }];
    }];
    if (order != 6) return 6;

    [document autosaveWithImplicitCancellability:YES completionHandler:^(NSError *error) {
        if (!error) order++;
    }];
    if (order != 7) return 7;
    // A draft with no destination must stay edited after a failed autosave.
    [document updateChangeCount:NSChangeDone];
    [document autosaveWithImplicitCancellability:NO completionHandler:^(NSError *error) {
        if (error) order++;
    }];
    return order == 8 && [document isDocumentEdited] ? 0 : 8;
}
