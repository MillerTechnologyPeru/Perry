// Check AppKit's class default, per-path overrides and derived paths.
@interface NSBezierPath
+ (id)bezierPath;
+ (long)defaultWindingRule;
+ (void)setDefaultWindingRule:(long)rule;
- (long)windingRule;
+ (double)defaultMiterLimit;
+ (void)setDefaultMiterLimit:(double)limit;
- (double)miterLimit;
- (void)setMiterLimit:(double)limit;
- (id)copy;
- (id)bezierPathByFlatteningPath;
@end

int main(void) {
    double original = [NSBezierPath defaultMiterLimit];
    if (original != 10) return 1;
    NSBezierPath *first = [NSBezierPath bezierPath];
    if ([NSBezierPath defaultWindingRule] != 0) return 5;
    [NSBezierPath setDefaultWindingRule:1];
    [NSBezierPath setDefaultMiterLimit:4.5];
    NSBezierPath *second = [NSBezierPath bezierPath];
    [NSBezierPath setDefaultWindingRule:0];
    if ([first windingRule] != 0 || [second windingRule] != 1) return 6;
    [NSBezierPath setDefaultMiterLimit:original];
    if ([first miterLimit] != original || [second miterLimit] != 4.5) return 2;
    [first setMiterLimit:7.25];
    NSBezierPath *copy = [first copy];
    NSBezierPath *flat = [first bezierPathByFlatteningPath];
    [first setMiterLimit:3];
    if ([copy miterLimit] != 7.25 || [flat miterLimit] != 7.25) return 3;
    if ([first miterLimit] != 3 || [second miterLimit] != 4.5) return 4;
    return 0;
}
