// Property lists (XML, binary and OpenStep, reading, writing and
// validation) and keyed archives (a graph of an app's NSSecureCoding class
// with a cycle, collections and Foundation values; secure decoding; an
// archiver with its own keys in XML; values that are freed as soon as they
// are encoded; date components with their calendar and time zone). Archives
// are printed as XML property lists, so their structure is compared exactly.

#import <Foundation/Foundation.h>
#include <stdio.h>

static void say(NSString *line) {
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

static NSString *xml(id plist) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSString *archiveXML(NSData *archive) {
    NSPropertyListFormat format = 0;
    id plist = [NSPropertyListSerialization propertyListWithData:archive options:0 format:&format error:NULL];
    return [NSString stringWithFormat:@"format %lu\n%@", (unsigned long)format, xml(plist)];
}

@interface Note : NSObject <NSSecureCoding>
@property (copy) NSString *title;
@property NSInteger count;
@property BOOL done;
@property double score;
@property (copy) NSArray<NSString *> *tags;
@property (weak) Note *parent;
@property (strong) Note *child;
@property (copy) NSData *payload;
@property (copy) NSDate *created;
@property (copy) NSDictionary<NSString *, NSNumber *> *extra;
@end

@implementation Note
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.title forKey:@"title"];
    [coder encodeInteger:self.count forKey:@"count"];
    [coder encodeBool:self.done forKey:@"done"];
    [coder encodeDouble:self.score forKey:@"score"];
    [coder encodeObject:self.tags forKey:@"tags"];
    [coder encodeConditionalObject:self.parent forKey:@"parent"];
    [coder encodeObject:self.child forKey:@"child"];
    [coder encodeObject:self.payload forKey:@"payload"];
    [coder encodeObject:self.created forKey:@"created"];
    [coder encodeObject:self.extra forKey:@"extra"];
    [coder encodeInt32:-7 forKey:@"small"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _title = [coder decodeObjectOfClass:NSString.class forKey:@"title"];
        _count = [coder decodeIntegerForKey:@"count"];
        _done = [coder decodeBoolForKey:@"done"];
        _score = [coder decodeDoubleForKey:@"score"];
        _tags = [coder decodeArrayOfObjectsOfClass:NSString.class forKey:@"tags"];
        _parent = [coder decodeObjectOfClass:Note.class forKey:@"parent"];
        _child = [coder decodeObjectOfClass:Note.class forKey:@"child"];
        _payload = [coder decodeObjectOfClass:NSData.class forKey:@"payload"];
        _created = [coder decodeObjectOfClass:NSDate.class forKey:@"created"];
        _extra = [coder decodeDictionaryWithKeysOfClass:NSString.class objectsOfClass:NSNumber.class forKey:@"extra"];
    }
    return self;
}
@end

static void propertyLists(void) {
    NSDictionary *plist = @{
        @"name": @"Perry & <friends>",
        @"count": @42,
        @"ratio": @0.25,
        @"negative": @-3,
        @"enabled": @YES,
        @"disabled": @NO,
        @"when": [NSDate dateWithTimeIntervalSince1970:1710052215],
        @"bytes": [@"hi!" dataUsingEncoding:NSUTF8StringEncoding],
        @"list": @[@"a", @1, @[], @{}],
        @"nested": @{@"z": @"last", @"a": @"first"},
        @"unicode": @"café ✓",
    };
    say(xml(plist));

    NSError *error = nil;
    NSData *binary = [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    NSPropertyListFormat format = 0;
    id back = [NSPropertyListSerialization propertyListWithData:binary options:NSPropertyListImmutable format:&format error:NULL];
    say([NSString stringWithFormat:@"binary: %@, round trip %d, format %lu, error %@",
         [[NSString alloc] initWithData:[binary subdataWithRange:NSMakeRange(0, 8)] encoding:NSASCIIStringEncoding],
         [back isEqual:plist], (unsigned long)format, error]);

    NSData *openStep = [@"{ name = \"Open Step\"; list = (a, \"b c\", <0102ff>); nested = { key = value; }; }" dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *parsed = [NSPropertyListSerialization propertyListWithData:openStep options:0 format:&format error:&error];
    say([NSString stringWithFormat:@"openstep: format %lu, %@ / %@ / %@ / %@", (unsigned long)format, parsed[@"name"],
         [parsed[@"list"] componentsJoinedByString:@"|"], parsed[@"nested"][@"key"], [parsed[@"list"][2] class] == nil ? @"?" :
         @([parsed[@"list"][2] isKindOfClass:NSData.class])]);

    // An XML plist can start with comments before the root element.
    NSString *commented = @"\n<!-- Settings -->\n<plist version=\"1.0\"><dict><key>a</key><array><string>x</string></array></dict></plist>";
    NSDictionary *mutable = [NSPropertyListSerialization propertyListWithData:[commented dataUsingEncoding:NSUTF8StringEncoding]
                                                                      options:NSPropertyListMutableContainers format:&format error:NULL];
    NSDictionary *immutable = [NSPropertyListSerialization propertyListWithData:binary options:NSPropertyListImmutable format:NULL error:NULL];
    say([NSString stringWithFormat:@"mutability: format %lu, mutable %d %d, immutable %d",
         (unsigned long)format, [mutable isKindOfClass:NSMutableDictionary.class], [mutable[@"a"] isKindOfClass:NSMutableArray.class],
         [immutable isKindOfClass:NSMutableDictionary.class]]);

    // XML and old-style text make mutable containers even when none are asked for.
    NSDictionary *fromXML = [NSPropertyListSerialization propertyListWithData:[commented dataUsingEncoding:NSUTF8StringEncoding]
                                                                      options:NSPropertyListImmutable format:NULL error:NULL];
    say([NSString stringWithFormat:@"as immutable: xml %d %d, openstep %d %d",
         [fromXML isKindOfClass:NSMutableDictionary.class], [fromXML[@"a"] isKindOfClass:NSMutableArray.class],
         [parsed isKindOfClass:NSMutableDictionary.class], [parsed[@"list"] isKindOfClass:NSMutableArray.class]]);

    id corrupt = [NSPropertyListSerialization propertyListWithData:[@"<plist><dict><key>x</dict>" dataUsingEncoding:NSUTF8StringEncoding]
                                                           options:0 format:NULL error:&error];
    NSError *writeError = nil;
    NSData *invalid = [NSPropertyListSerialization dataWithPropertyList:@{@"null": NSNull.null} format:NSPropertyListXMLFormat_v1_0
                                                                options:0 error:&writeError];
    say([NSString stringWithFormat:@"errors: %@ %@ %ld; write %@ %@ %ld; valid %d %d %d", corrupt, error.domain, (long)error.code, invalid,
         writeError.domain, (long)writeError.code,
         [NSPropertyListSerialization propertyList:plist isValidForFormat:NSPropertyListXMLFormat_v1_0],
         [NSPropertyListSerialization propertyList:@[NSNull.null] isValidForFormat:NSPropertyListBinaryFormat_v1_0],
         [NSPropertyListSerialization propertyList:@{@1: @"x"} isValidForFormat:NSPropertyListXMLFormat_v1_0]]);
}

static void archives(void) {
    Note *root = [Note new];
    root.title = @"Groceries";
    root.count = 3;
    root.done = NO;
    root.score = 4.5;
    root.tags = @[@"home", @"weekly"];
    root.payload = [@"xyz" dataUsingEncoding:NSUTF8StringEncoding];
    root.created = [NSDate dateWithTimeIntervalSinceReferenceDate:700000000];
    root.extra = @{@"priority": @2};
    Note *child = [Note new];
    child.title = @"Milk";
    child.done = YES;
    child.parent = root;
    root.child = child;

    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:root requiringSecureCoding:YES error:&error];
    say([NSString stringWithFormat:@"archive: error %@", error]);
    say(archiveXML(archive));

    Note *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:Note.class fromData:archive error:&error];
    say([NSString stringWithFormat:@"decoded: %@ %ld %d %.1f %@ %@ %@ %@, child %@ %d, cycle %d, error %@", decoded.title, (long)decoded.count,
         decoded.done, decoded.score, [decoded.tags componentsJoinedByString:@","],
         [[NSString alloc] initWithData:decoded.payload encoding:NSUTF8StringEncoding],
         @(decoded.created.timeIntervalSinceReferenceDate), decoded.extra[@"priority"], decoded.child.title, decoded.child.done,
         decoded.child.parent == decoded, error]);

    NSError *classError = nil;
    id wrong = [NSKeyedUnarchiver unarchivedObjectOfClass:NSString.class fromData:archive error:&classError];
    say([NSString stringWithFormat:@"wrong class: %@ %@ %ld", wrong, classError.domain, (long)classError.code]);

    NSData *collection = [NSKeyedArchiver archivedDataWithRootObject:@[@"one", @2, @3.5, @YES, [NSNull null],
        [NSURL URLWithString:@"https://example.com/a"], [NSSet setWithObject:@"s"], [@"mut" mutableCopy],
        [[NSUUID alloc] initWithUUIDString:@"E621E1F8-C36C-495A-93FC-0C247A3E6E5F"]] requiringSecureCoding:NO error:NULL];
    say(archiveXML(collection));
    NSArray *roundTrip = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:NSArray.class, NSString.class, NSNumber.class,
        NSNull.class, NSURL.class, NSSet.class, NSUUID.class, nil] fromData:collection error:&error];
    say([NSString stringWithFormat:@"collection: %lu items, %@ %@ %@ %@, error %@", (unsigned long)roundTrip.count, roundTrip[0],
         [roundTrip[5] absoluteString], [roundTrip[8] UUIDString], [roundTrip[7] class] == nil ? @"?" : @([roundTrip[7] isKindOfClass:NSString.class]),
         error]);

    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
    archiver.outputFormat = NSPropertyListXMLFormat_v1_0;
    [archiver encodeObject:@"hello" forKey:@"greeting"];
    [archiver encodeInteger:42 forKey:@"answer"];
    [archiver encodeBool:YES forKey:@"flag"];
    [archiver encodeObject:nil forKey:@"nothing"];
    [archiver finishEncoding];
    NSData *encoded = archiver.encodedData;
    say([[NSString alloc] initWithData:encoded encoding:NSUTF8StringEncoding]);
    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:encoded error:NULL];
    unarchiver.requiresSecureCoding = NO;
    say([NSString stringWithFormat:@"read back: %@ %ld %d, nothing %@, has answer %d missing %d",
         [unarchiver decodeObjectForKey:@"greeting"], (long)[unarchiver decodeIntegerForKey:@"answer"],
         [unarchiver decodeBoolForKey:@"flag"], [unarchiver decodeObjectForKey:@"nothing"],
         [unarchiver containsValueForKey:@"answer"], [unarchiver containsValueForKey:@"missing"]]);
}

// An archive with a class this process doesn't have, as PyObjC writes its
// strings: the object is decoded as the first class in its hierarchy that
// is here, NSString.
static void foreignClasses(void) {
    NSString *xml = @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
        "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">"
        "<plist version=\"1.0\"><dict>"
        "<key>$archiver</key><string>NSKeyedArchiver</string><key>$version</key><integer>100000</integer>"
        "<key>$top</key><dict><key>root</key><dict><key>CF$UID</key><integer>1</integer></dict></dict>"
        "<key>$objects</key><array>"
        "<string>$null</string>"
        "<dict><key>NS.keys</key><array><dict><key>CF$UID</key><integer>2</integer></dict></array>"
        "<key>NS.objects</key><array><dict><key>CF$UID</key><integer>3</integer></dict></array>"
        "<key>$class</key><dict><key>CF$UID</key><integer>5</integer></dict></dict>"
        "<string>author</string>"
        "<dict><key>pytype</key><integer>1</integer><key>NS.string</key><string>mosky</string>"
        "<key>$class</key><dict><key>CF$UID</key><integer>4</integer></dict></dict>"
        "<dict><key>$classname</key><string>OC_PythonString</string>"
        "<key>$classes</key><array><string>OC_PythonString</string><string>NSString</string><string>NSObject</string></array>"
        "<key>$classhints</key><array><string>NSString</string></array></dict>"
        "<dict><key>$classname</key><string>NSMutableDictionary</string>"
        "<key>$classes</key><array><string>NSMutableDictionary</string><string>NSDictionary</string><string>NSObject</string></array></dict>"
        "</array></dict></plist>";
    NSData *archive = [xml dataUsingEncoding:NSUTF8StringEncoding];
    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:archive error:NULL];
    unarchiver.requiresSecureCoding = NO;
    NSDictionary *root = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
    id author = root[@"author"];
    say([NSString stringWithFormat:@"foreign class: %@ string %d, error %@", author,
         [author isKindOfClass:NSString.class], unarchiver.error]);
}

enum { TemporaryCount = 64 };

// A value made anew at each call: two of a class, then two of the next.
static id temporary(int index) {
    switch ((index / 2) % 5) {
        case 0: return [[NSString alloc] initWithFormat:@"a string made for key %d and freed after it", index];
        case 1: return [[NSDate alloc] initWithTimeIntervalSinceReferenceDate:700000000.25 + index];
        case 2: return [[NSNumber alloc] initWithLongLong:0x7000000000000000LL + index];
        case 3: {
            uint8_t bytes[12];
            for (int offset = 0; offset < 12; offset++) bytes[offset] = (uint8_t)(index * 7 + offset);
            return [[NSData alloc] initWithBytes:bytes length:sizeof(bytes)];
        }
        default: return [[NSMutableString alloc] initWithFormat:@"a mutable string made for key %d", index];
    }
}

static NSString *shown(id value) {
    if ([value isKindOfClass:NSString.class]) return [NSString stringWithFormat:@"string \"%@\"", value];
    if ([value isKindOfClass:NSDate.class]) return [NSString stringWithFormat:@"date %.2f", [value timeIntervalSinceReferenceDate]];
    if ([value isKindOfClass:NSNumber.class]) return [NSString stringWithFormat:@"number %lld", [value longLongValue]];
    if ([value isKindOfClass:NSData.class]) {
        NSMutableString *hex = [NSMutableString stringWithString:@"data "];
        const uint8_t *bytes = [value bytes];
        for (NSUInteger offset = 0; offset < [value length]; offset++) [hex appendFormat:@"%02x", bytes[offset]];
        return hex;
    }
    return value == nil ? @"nothing" : @"another class";
}

// An object whose values exist only while each is encoded: the next one is
// made when the last is already freed, and can have its address.
@interface Passing : NSObject <NSCoding>
@property (strong) NSArray *values;
@end

@implementation Passing
- (void)encodeWithCoder:(NSCoder *)coder {
    for (int index = 0; index < TemporaryCount; index++) {
        @autoreleasepool {
            id value = temporary(index);
            [coder encodeObject:value forKey:[NSString stringWithFormat:@"value%d", index]];
        }
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        NSMutableArray *values = [NSMutableArray array];
        for (int index = 0; index < TemporaryCount; index++) {
            [values addObject:[coder decodeObjectForKey:[NSString stringWithFormat:@"value%d", index]] ?: NSNull.null];
        }
        _values = values;
    }
    return self;
}
@end

// Each value comes back under its own key, though no two were alive at
// once while they were encoded.
static void temporaries(void) {
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:[Passing new] requiringSecureCoding:NO error:&error];
    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:archive error:NULL];
    unarchiver.requiresSecureCoding = NO;
    Passing *decoded = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
    say([NSString stringWithFormat:@"temporaries: %lu values, error %@ %@", (unsigned long)decoded.values.count, error, unarchiver.error]);
    int equal = 0;
    for (int index = 0; index < (int)decoded.values.count; index++) {
        id value = decoded.values[index];
        BOOL same = [value isEqual:temporary(index)];
        equal += same;
        say([NSString stringWithFormat:@"value%d: %@, equal %d", index, shown(value), same]);
    }
    say([NSString stringWithFormat:@"temporaries equal: %d of %d", equal, TemporaryCount]);
}

static NSDateComponents *archived(NSDateComponents *components) {
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:components requiringSecureCoding:YES error:&error];
    NSDateComponents *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:NSDateComponents.class fromData:archive error:&error];
    say([NSString stringWithFormat:@"date components: equal %d, hash %d, copy %d, error %@", [decoded isEqual:components],
         decoded.hash == components.hash, [[components copy] isEqual:decoded], error]);
    return decoded;
}

// Date components through a secure keyed archive: components that are
// undefined stay so, and the calendar and time zone come back with theirs.
// The last archive is written out by hand with the keys Darwin's have.
static void dateComponents(void) {
    say([NSString stringWithFormat:@"secure coding: %d %d %d, coding %d %d %d", NSDateComponents.supportsSecureCoding,
         NSCalendar.supportsSecureCoding, NSTimeZone.supportsSecureCoding, [NSDateComponents conformsToProtocol:@protocol(NSSecureCoding)],
         [NSCalendar conformsToProtocol:@protocol(NSCoding)], [NSTimeZone conformsToProtocol:@protocol(NSSecureCoding)]]);

    NSDateComponents *hour = [NSDateComponents new];
    hour.hour = 8;
    NSDateComponents *decoded = archived(hour);
    say([NSString stringWithFormat:@"an hour: %ld, undefined %d %d %d %d, leap %d, calendar %@, zone %@", (long)decoded.hour,
         decoded.year == NSDateComponentUndefined, decoded.minute == NSDateComponentUndefined, decoded.weekday == NSDateComponentUndefined,
         decoded.nanosecond == NSDateComponentUndefined, decoded.leapMonth, decoded.calendar, decoded.timeZone]);

    NSDateComponents *all = [NSDateComponents new];
    all.era = 1;
    all.year = 2027;
    all.month = 2;
    all.day = 28;
    all.hour = 23;
    all.minute = 59;
    all.second = 58;
    all.nanosecond = 123456789;
    all.weekday = 1;
    all.weekdayOrdinal = 4;
    all.quarter = 1;
    all.weekOfMonth = 5;
    all.weekOfYear = 9;
    all.yearForWeekOfYear = 2027;
    all.leapMonth = YES;
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.locale = [NSLocale localeWithLocaleIdentifier:@"fr_FR"];
    calendar.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Tokyo"];
    calendar.firstWeekday = 2;
    calendar.minimumDaysInFirstWeek = 4;
    all.calendar = calendar;
    all.timeZone = [NSTimeZone timeZoneWithName:@"Europe/Paris"];
    decoded = archived(all);
    say([NSString stringWithFormat:@"all: %ld %ld-%ld-%ld %ld:%ld:%ld.%ld, weekday %ld %ld, quarter %ld, weeks %ld %ld %ld, leap %d",
         (long)decoded.era, (long)decoded.year, (long)decoded.month, (long)decoded.day, (long)decoded.hour, (long)decoded.minute,
         (long)decoded.second, (long)decoded.nanosecond, (long)decoded.weekday, (long)decoded.weekdayOrdinal, (long)decoded.quarter,
         (long)decoded.weekOfMonth, (long)decoded.weekOfYear, (long)decoded.yearForWeekOfYear, decoded.leapMonth]);
    say([NSString stringWithFormat:@"calendar: %@ %@ %@ %lu %lu, equal %d, zone %@ equal %d", decoded.calendar.calendarIdentifier,
         decoded.calendar.locale.localeIdentifier, decoded.calendar.timeZone.name, (unsigned long)decoded.calendar.firstWeekday,
         (unsigned long)decoded.calendar.minimumDaysInFirstWeek, [decoded.calendar isEqual:all.calendar], decoded.timeZone.name,
         [decoded.timeZone isEqual:all.timeZone]]);

    NSDateComponents *common = [NSDateComponents new];
    common.leapMonth = NO;
    decoded = archived(common);
    say([NSString stringWithFormat:@"no leap month: %d, equal to new %d, hash %d", decoded.leapMonth, [common isEqual:[NSDateComponents new]],
         common.hash == [NSDateComponents new].hash]);

    NSString *xml = @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
        "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">"
        "<plist version=\"1.0\"><dict>"
        "<key>$archiver</key><string>NSKeyedArchiver</string><key>$version</key><integer>100000</integer>"
        "<key>$top</key><dict><key>root</key><dict><key>CF$UID</key><integer>1</integer></dict></dict>"
        "<key>$objects</key><array>"
        "<string>$null</string>"
        "<dict><key>NS.era</key><integer>1</integer><key>NS.year</key><integer>2027</integer><key>NS.month</key><integer>3</integer>"
        "<key>NS.day</key><integer>4</integer><key>NS.hour</key><integer>5</integer><key>NS.minute</key><integer>6</integer>"
        "<key>NS.second</key><integer>7</integer><key>NS.nanosec</key><integer>8</integer><key>NS.weekday</key><integer>5</integer>"
        "<key>NS.weekdayOrdinal</key><integer>1</integer><key>NS.quarter</key><integer>2</integer>"
        "<key>NS.weekOfMonth</key><integer>1</integer><key>NS.weekOfYear</key><integer>9</integer>"
        "<key>NS.yearForWOY</key><integer>2026</integer><key>NS.week</key><integer>10</integer>"
        "<key>NS.leapMonth</key><integer>1</integer><key>NS.timezone</key><dict><key>CF$UID</key><integer>2</integer></dict>"
        "<key>$class</key><dict><key>CF$UID</key><integer>5</integer></dict></dict>"
        "<dict><key>NS.name</key><dict><key>CF$UID</key><integer>3</integer></dict>"
        "<key>$class</key><dict><key>CF$UID</key><integer>4</integer></dict></dict>"
        "<string>America/Lima</string>"
        "<dict><key>$classname</key><string>NSTimeZone</string>"
        "<key>$classes</key><array><string>NSTimeZone</string><string>NSObject</string></array></dict>"
        "<dict><key>$classname</key><string>NSDateComponents</string>"
        "<key>$classes</key><array><string>NSDateComponents</string><string>NSObject</string></array></dict>"
        "</array></dict></plist>";
    NSError *error = nil;
    NSDateComponents *written = [NSKeyedUnarchiver unarchivedObjectOfClass:NSDateComponents.class
                                                                  fromData:[xml dataUsingEncoding:NSUTF8StringEncoding] error:&error];
    say([NSString stringWithFormat:@"written: %ld %ld-%ld-%ld %ld:%ld:%ld.%ld, weekday %ld %ld, quarter %ld, weeks %ld %ld %ld %ld, leap %d, "
         "zone %@, calendar %@, error %@", (long)written.era, (long)written.year, (long)written.month, (long)written.day, (long)written.hour,
         (long)written.minute, (long)written.second, (long)written.nanosecond, (long)written.weekday, (long)written.weekdayOrdinal,
         (long)written.quarter, (long)written.weekOfMonth, (long)written.weekOfYear, (long)written.yearForWeekOfYear,
         (long)[written valueForComponent:(NSCalendarUnit)(1 << 8)], written.leapMonth, written.timeZone.name, written.calendar, error]);
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        propertyLists();
        archives();
        foreignClasses();
        temporaries();
        dateComponents();
    }
    return 0;
}
