// Reciprocal bindings can notify each other synchronously through KVO.
@interface NSObject { Class isa; }
+ (id)new;
- (void)bind:(id)name toObject:(id)object withKeyPath:(id)path options:(id)options;
- (void)unbind:(id)name;
@end

@interface Node : NSObject {
    id _item;
}
- (id)item;
- (void)setItem:(id)value;
@end

static int writes;
extern void exit(int);
@implementation Node
- (id)item { return _item; }
- (void)setItem:(id)value {
    if (++writes > 20) exit(10);
    _item = value;
}
@end

int main(void) {
    Node *a = [Node new], *b = [Node new];
    [a bind:@"item" toObject:b withKeyPath:@"item" options:0];
    [b bind:@"item" toObject:a withKeyPath:@"item" options:0];
    [a setItem:@"first"];
    if (![a item] || [a item] != [b item]) return 1;
    id second = @"second";
    [b setItem:second];
    if ([a item] != [b item] || [a item] != second) return 2;
    [a unbind:@"item"];
    [b unbind:@"item"];
    return 0;
}
