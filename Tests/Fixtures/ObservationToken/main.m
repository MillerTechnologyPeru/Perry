// Compile with blocks and link with the Swift fixture and Foundation.
extern int puts(const char *);
@interface NSNotificationCenter
+ (id)defaultCenter;
- (id)addObserverForName:(id)name object:(id)object queue:(id)queue usingBlock:(void (^)(id))block;
- (void)postNotificationName:(id)name object:(id)object;
@end
static int count;
static int post(void) {
    count = 0;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"TokenTest" object:0];
    return count;
}
extern int exercise(id, id, id, int (*)(void));
int main(void) {
    id c = [NSNotificationCenter defaultCenter];
    id a = [c addObserverForName:@"TokenTest" object:0 queue:0 usingBlock:^(id note){ ++count; }];
    id b = [c addObserverForName:@"TokenTest" object:0 queue:0 usingBlock:^(id note){ ++count; }];
    int result = exercise(c, a, b, post);
    if (!result) puts("PASS token identity, hashing, copy lifetime and explicit removal");
    return result;
}
