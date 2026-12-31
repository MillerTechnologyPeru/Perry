// Intel macOS, link AppKit. Reverse a closed contour and an open cubic.
typedef struct { double x, y; } Point;
@interface NSBezierPath
+ (id)bezierPath;
- (id)bezierPathByReversingPath;
- (long)elementCount;
- (long)elementAtIndex:(long)i associatedPoints:(Point *)p;
- (void)moveToPoint:(Point)p;
- (void)lineToPoint:(Point)p;
- (void)curveToPoint:(Point)p controlPoint1:(Point)a controlPoint2:(Point)b;
- (void)closePath;
- (void)setLineWidth:(double)width;
- (double)lineWidth;
- (void)removeAllPoints;
@end

static int at(NSBezierPath *path, long index, long kind, double x, double y) {
    Point points[3];
    return [path elementAtIndex:index associatedPoints:points] == kind &&
        (kind == 3 || (points[0].x == x && points[0].y == y));
}

int main(void) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    if ([[path bezierPathByReversingPath] elementCount]) return 1;
    [path setLineWidth:4.5];
    [path moveToPoint:(Point){1, 2}];
    [path lineToPoint:(Point){3, 4}];
    [path lineToPoint:(Point){5, 1}];
    [path closePath];
    [path moveToPoint:(Point){6, 7}];
    [path curveToPoint:(Point){12, 13} controlPoint1:(Point){8, 9} controlPoint2:(Point){10, 11}];

    NSBezierPath *reverse = [path bezierPathByReversingPath];
    if ([reverse elementCount] != 6 || [reverse lineWidth] != 4.5) return 2;
    if (!at(reverse, 4, 0, 12, 13)) return 3;
    Point points[3];
    if ([reverse elementAtIndex:5 associatedPoints:points] != 2 ||
        points[0].x != 10 || points[0].y != 11 || points[1].x != 8 ||
        points[1].y != 9 || points[2].x != 6 || points[2].y != 7) return 4;
    if (!at(reverse, 0, 0, 5, 1) || !at(reverse, 1, 1, 3, 4) ||
        !at(reverse, 2, 1, 1, 2) || !at(reverse, 3, 3, 0, 0)) return 5;
    NSBezierPath *again = [reverse bezierPathByReversingPath];
    [reverse removeAllPoints];
    if ([path elementCount] != 6 || !at(path, 0, 0, 1, 2)) return 6;
    if ([again elementCount] != 6 || !at(again, 0, 0, 1, 2) ||
        !at(again, 3, 3, 0, 0) || !at(again, 5, 2, 8, 9)) return 7;
    return 0;
}
