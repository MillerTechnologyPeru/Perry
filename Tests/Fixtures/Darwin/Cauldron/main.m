// JavaScriptCore as both Apple's and Perry's Android provider run it, which is over an asynchronous engine
// (androidx.javascriptengine): the part of the Objective-C API whose output is the same on both. Values
// of each type and their conversions, properties, calling, constructing, exceptions and the exception
// handler, and native code called from scripts the way that works there: blocks and exported methods
// awaited (they return promises on Android, which also settle after the evaluation that called them),
// and exported properties read and written. Errors print by name, as their messages differ.

#import <Foundation/Foundation.h>
#import <JavaScriptCore/JavaScriptCore.h>
#include <stdio.h>

static void say(NSString *line) {
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

@protocol PointExports <JSExport>
@property double x;
@property double y;
@property (readonly) double length;
- (NSString *)describeWithPrefix:(NSString *)prefix;
JSExportAs(scale, - (void)scaleBy:(double)factor);
@end

@interface Pointer2D : NSObject <PointExports>
@property double hidden;
@end

@implementation Pointer2D
@synthesize x, y;
- (double)length { return sqrt(x * x + y * y); }
- (NSString *)describeWithPrefix:(NSString *)prefix { return [NSString stringWithFormat:@"%@(%g, %g)", prefix, x, y]; }
- (void)scaleBy:(double)factor { x *= factor; y *= factor; }
@end

static NSString *kind(JSValue *value) {
    if (value.isUndefined) return @"undefined";
    if (value.isNull) return @"null";
    if (value.isBoolean) return @"boolean";
    if (value.isNumber) return @"number";
    if (value.isString) return @"string";
    if (value.isArray) return @"array";
    if (value.isDate) return @"date";
    if (value.isObject) return @"object";
    return @"?";
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        JSContext *context = [JSContext new];
        say([NSString stringWithFormat:@"eval: %@ %@ %@ %@", [context evaluateScript:@"1 + 2 * 3"], [context evaluateScript:@"'a' + 'b'"],
             [context evaluateScript:@"[1, 2, 3].map(n => n * n).join('-')"], [context evaluateScript:@"typeof Symbol()"]]);
        for (NSString *script in @[@"undefined", @"null", @"true", @"42.5", @"'text'", @"[1, 'two']", @"new Date(0)", @"({a: 1})",
                                   @"(function () {})"]) {
            say([NSString stringWithFormat:@"kind %@: %@", script, kind([context evaluateScript:script])]);
        }

        // Conversions out.
        JSValue *object = [context evaluateScript:@"({name: 'Perry', count: 3, ratio: 0.5, ok: true, list: [1, 'x', null], nested: {deep: [true]}})"];
        NSDictionary *dictionary = [object toDictionary];
        NSArray *keys = [dictionary.allKeys sortedArrayUsingSelector:@selector(compare:)];
        say([NSString stringWithFormat:@"toDictionary: %@; count %@ ratio %@ ok %@ list %@ nested %@", [keys componentsJoinedByString:@","],
             dictionary[@"count"], dictionary[@"ratio"], dictionary[@"ok"], [dictionary[@"list"] componentsJoinedByString:@"|"],
             [dictionary[@"nested"][@"deep"] firstObject]]);
        JSValue *number = [context evaluateScript:@"3.75"];
        say([NSString stringWithFormat:@"numbers: double %.2f int32 %d uint32 %u bool %d string %@ number %@", [number toDouble], [number toInt32],
             [number toUInt32], [number toBool], [number toString], [number toNumber]]);
        say([NSString stringWithFormat:@"strings: %@ %@ %@, null %@ undefined %@", [[context evaluateScript:@"[1,2]"] toString],
             [[context evaluateScript:@"({})"] toString], [[context evaluateScript:@"false"] toString],
             [[context evaluateScript:@"null"] toObject], [[context evaluateScript:@"undefined"] toObject]]);
        NSDate *date = [[context evaluateScript:@"new Date(86400000)"] toDate];
        say([NSString stringWithFormat:@"date: %.0f, array %@", date.timeIntervalSince1970,
             [[[context evaluateScript:@"[3, 'b', true]"] toArray] componentsJoinedByString:@","]]);

        // Conversions in.
        context[@"fromObjC"] = @{@"title": @"hello", @"values": @[@1, @2.5, @YES], @"none": [NSNull null], @"when": [NSDate dateWithTimeIntervalSince1970:1000]};
        say([NSString stringWithFormat:@"in: %@", [context evaluateScript:@"JSON.stringify([fromObjC.title, fromObjC.values, fromObjC.none, typeof fromObjC.values[2], fromObjC.when instanceof Date, fromObjC.when.getTime()])"]]);
        JSValue *made = [JSValue valueWithNewObjectInContext:context];
        made[@"a"] = @1;
        [made setValue:@"two" forProperty:@"b"];
        made[@"list"] = [JSValue valueWithNewArrayInContext:context];
        made[@"list"][0] = @"zero";
        [made[@"list"] setValue:@"one" atIndex:1];
        say([NSString stringWithFormat:@"built: %@, has b %d c %d, deleted %d, length %@", [context[@"JSON"] invokeMethod:@"stringify" withArguments:@[made]],
             [made hasProperty:@"b"], [made hasProperty:@"c"], [made deleteProperty:@"a"], made[@"list"][@"length"]]);
        say([NSString stringWithFormat:@"values: %@ %@ %@ %@ %@ %@", [JSValue valueWithBool:YES inContext:context], [JSValue valueWithDouble:1.5 inContext:context],
             [JSValue valueWithInt32:-7 inContext:context], [JSValue valueWithNullInContext:context], [JSValue valueWithUndefinedInContext:context],
             [JSValue valueWithNewRegularExpressionFromPattern:@"a+" flags:@"g" inContext:context]]);

        // Equality and instances.
        JSValue *one = [JSValue valueWithInt32:1 inContext:context];
        say([NSString stringWithFormat:@"equality: %d %d %d %d, instance %d", [one isEqualToObject:@1], [one isEqualToObject:@"1"],
             [one isEqualWithTypeCoercionToObject:@"1"], [one isEqualToObject:[JSValue valueWithDouble:1 inContext:context]],
             [[context evaluateScript:@"[]"] isInstanceOf:context[@"Array"]]]);

        // Calling.
        [context evaluateScript:@"function add(a, b) { return a + b; } function Box(v) { this.v = v; } Box.prototype.twice = function () { return this.v * 2; };"];
        JSValue *box = [context[@"Box"] constructWithArguments:@[@21]];
        say([NSString stringWithFormat:@"call: %@, construct %@, invoke %@, missing %@", [context[@"add"] callWithArguments:@[@2, @3]], box[@"v"],
             [box invokeMethod:@"twice" withArguments:@[]], [context[@"nothing"] callWithArguments:@[]]]);
        [context evaluateScript:@"const kept = 7; let counter = 1; class Counter { next() { return ++counter; } }"];
        say([NSString stringWithFormat:@"declarations: %@ %@", [context evaluateScript:@"kept + new Counter().next()"], [context evaluateScript:@"typeof kept"]]);

        // Exceptions.
        JSValue *thrown = [context evaluateScript:@"null.property"];
        say([NSString stringWithFormat:@"exception: result %@, name %@, has message %d, cleared %d", kind(thrown), context.exception[@"name"],
             [context.exception[@"message"] toString].length > 0, ({ context.exception = nil; context.exception == nil; })]);
        __block NSMutableArray *caught = [NSMutableArray array];
        context.exceptionHandler = ^(JSContext *where, JSValue *exception) {
            [caught addObject:[exception[@"name"] toString]];
            where.exception = exception;
        };
        [context evaluateScript:@"throw new RangeError('out')"];
        [context evaluateScript:@"undefinedFunction()"];
        [context evaluateScript:@"JSON.parse('{')"];
        say([NSString stringWithFormat:@"handler: %@, exception kept %@", [caught componentsJoinedByString:@","], context.exception[@"name"]]);
        context.exception = nil;

        // Blocks, awaited.
        context[@"multiply"] = ^(double a, double b) { return a * b; };
        context[@"greet"] = ^NSString *(NSString *name) { return [@"hi " stringByAppendingString:name]; };
        context[@"info"] = ^{
            NSArray *arguments = [JSContext currentArguments];
            JSValue *this = [JSContext currentThis];
            return [NSString stringWithFormat:@"%lu args, first %@, this has tag %d", (unsigned long)arguments.count, arguments.firstObject, [this hasProperty:@"tag"]];
        };
        __block NSMutableArray *seen = [NSMutableArray array];
        context[@"record"] = ^(NSString *what) { [seen addObject:what]; };
        [context evaluateScript:@"var results = []; (async function () { results.push(await multiply(6, 7)); results.push(await greet('Perry')); "
         "results.push(await ({tag: 1, info}).info(5, 'x')); record('first'); record('second'); return 'done'; })();"];
        say([NSString stringWithFormat:@"blocks: %@; recorded %@", [context evaluateScript:@"JSON.stringify(results)"], [seen componentsJoinedByString:@","]]);
        say([NSString stringWithFormat:@"block kind: %@", [context evaluateScript:@"typeof multiply"]]);

        // An exported object.
        Pointer2D *point = [Pointer2D new];
        point.x = 3;
        point.y = 4;
        context[@"point"] = point;
        [context evaluateScript:@"var described = []; (async function () { described.push(await point.describeWithPrefix('P')); })();"];
        say([NSString stringWithFormat:@"export: %@ %@", [context evaluateScript:@"[point.x, point.y, point.length, typeof point.hidden, typeof point.scaleBy, typeof point.scale].join(' ')"],
             [context evaluateScript:@"described.join()"]]);
        [context evaluateScript:@"point.x = 6; point.scale(0.5);"];
        say([NSString stringWithFormat:@"export changed: %g %g, round trip %d, now %@", point.x, point.y, [context[@"point"] toObject] == point,
             [context evaluateScript:@"point.x + ',' + point.y + ',' + point.length"]]);
        say([NSString stringWithFormat:@"global: %@", [context.globalObject[@"Math"][@"PI"] toString]]);
    }
    return 0;
}
