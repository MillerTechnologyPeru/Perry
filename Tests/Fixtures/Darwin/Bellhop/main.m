// What an app's controllers count on from the kit around them: a value
// transformer made from a class of the name asked for, and on a Mac, menu
// items whose enabled state is bound, a pop-up button with no arrow, and a
// content view that takes the place of another. On iOS, an alert's text
// fields and a cell's accessories while it is edited.

#import <dlfcn.h>
#import <Foundation/Foundation.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#else
#import <UIKit/UIKit.h>
#endif

@interface ConnectedTransformer : NSValueTransformer
@end

@implementation ConnectedTransformer
+ (Class)transformedValueClass { return NSString.class; }
- (id)transformedValue:(id)value { return [value boolValue] ? @"Connected" : @"Not Connected"; }
@end

static void transformers(void) {
    printf("registered before: %d\n", [NSValueTransformer.valueTransformerNames containsObject:@"ConnectedTransformer"]);
    NSValueTransformer *made = [NSValueTransformer valueTransformerForName:@"ConnectedTransformer"];
    printf("made: %s, %s\n", NSStringFromClass(made.class).UTF8String, [[made transformedValue:@YES] UTF8String]);
    printf("registered after: %d, the same again: %d\n", [NSValueTransformer.valueTransformerNames containsObject:@"ConnectedTransformer"],
           made == [NSValueTransformer valueTransformerForName:@"ConnectedTransformer"]);
    printf("of another class: %s\n", [[NSValueTransformer valueTransformerForName:@"NSString"] description].UTF8String ?: "none");
    printf("of no class: %s\n", [[NSValueTransformer valueTransformerForName:@"Concierge"] description].UTF8String ?: "none");
}

#if TARGET_OS_OSX
@interface Desk : NSObject
@property (nonatomic) BOOL canRing, validates;
@property (nonatomic) int asked;
@end

@implementation Desk
- (void)ring:(id)sender {}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    self.asked++;
    return self.validates;
}
@end

// An enabled state that is bound is read again as the menu updates, and
// takes the place of validation.
static void menus(void) {
    for (int automatic = 1; automatic >= 0; automatic--) {
        for (int bound = 0; bound < 3; bound++) {
            Desk *desk = [Desk new];
            desk.canRing = bound == 1;
            desk.validates = bound != 1;
            NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Desk"];
            menu.autoenablesItems = automatic;
            NSMenuItem *item = [menu addItemWithTitle:@"Ring" action:@selector(ring:) keyEquivalent:@""];
            item.target = desk;
            if (bound < 2) [item bind:@"enabled" toObject:desk withKeyPath:@"self.canRing" options:nil];
            [menu update];
            printf("%s, %s: enabled %d, asked %d times", automatic ? "enabling items" : "not enabling items",
                   bound == 2 ? "not bound" : bound ? "bound to yes" : "bound to no", item.enabled, desk.asked);
            [desk setValue:@(!desk.canRing) forKey:@"canRing"];
            [menu update];
            printf("; changed: enabled %d\n", item.enabled);
            if (bound < 2) [item unbind:@"enabled"];
        }
    }
}

static void popUps(void) {
    for (NSUInteger position = 0; position < 3; position++) {
        NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 150, 26) pullsDown:NO];
        [button addItemWithTitle:@"Floors"];
        NSPopUpButtonCell *cell = button.cell;
        CGFloat arrowed = button.intrinsicContentSize.width;
        NSUInteger first = cell.arrowPosition;
        cell.arrowPosition = position;
        printf("arrow %lu, then %lu: narrower %d\n", (unsigned long)first, (unsigned long)cell.arrowPosition,
               button.intrinsicContentSize.width < arrowed - 10);
    }
}

/// A window too small for its boxes, shown by an app with a menu bar, grows
/// down to fit them if they resist being squeezed more than it holds its size.
static void fits(float resistance) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 300, 300, 60)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing:NSBackingStoreBuffered defer:YES];
    window.releasedWhenClosed = NO;
    NSView *content = window.contentView;
    NSButton *last = nil;
    for (int count = 0; count < 4; count++) {
        NSButton *box = [NSButton checkboxWithTitle:@"Box" target:nil action:nil];
        box.translatesAutoresizingMaskIntoConstraints = NO;
        [box setContentCompressionResistancePriority:resistance forOrientation:NSLayoutConstraintOrientationVertical];
        [content addSubview:box];
        [box.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20].active = YES;
        [box.topAnchor constraintEqualToAnchor:last ? last.bottomAnchor : content.topAnchor constant:last ? 6 : 20].active = YES;
        last = box;
    }
    [last.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-20].active = YES;
    CGFloat needed = 40 + 18 + 4 * last.intrinsicContentSize.height, top = NSMaxY(window.frame);
    [window orderFront:nil];
    [window layoutIfNeeded];
    printf("resisting %g: as high as needed %d, unchanged %d, its top kept %d, the last whole %d\n", resistance,
           content.frame.size.height == needed, content.frame.size.height == 60, NSMaxY(window.frame) == top,
           last.frame.size.height == last.intrinsicContentSize.height);
    [window orderOut:nil];
}

/// A secure field archived with an ordinary cell, as Interface Builder does
/// for a text field whose class was changed, comes back with a secure one.
static void secureFields(void) {
    NSSecureTextField *field = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    NSTextFieldCell *plain = [[NSTextFieldCell alloc] initTextCell:@"secret"];
    plain.placeholderString = @"Password";
    plain.bezeled = plain.editable = plain.selectable = plain.drawsBackground = YES;
    plain.alignment = NSTextAlignmentRight;
    plain.font = [NSFont systemFontOfSize:17];
    plain.formatter = [NSNumberFormatter new];
    field.cell = plain;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:field requiringSecureCoding:NO error:NULL];
    NSKeyedUnarchiver *reader = [[NSKeyedUnarchiver alloc] initForReadingFromData:archive error:NULL];
    reader.requiresSecureCoding = NO;
    NSSecureTextField *read = [reader decodeObjectForKey:NSKeyedArchiveRootObjectKey];
    NSTextFieldCell *cell = read.cell;
    printf("secure field: cell %s, value '%s', placeholder %s, font %g, bezeled %d, editable %d, aligned %ld, background %d, formatter %d\n",
           NSStringFromClass(cell.class).UTF8String, read.stringValue.UTF8String, cell.placeholderString.UTF8String, cell.font.pointSize,
           cell.bezeled, cell.editable, (long)cell.alignment, cell.drawsBackground, cell.formatter != nil);
}

static NSTextField *field(NSWindow *window, NSTextField *field, NSString *name, CGFloat x, CGFloat y) {
    field.frame = NSMakeRect(x, y, 90, 22);
    field.identifier = name;
    [window.contentView addSubview:field];
    return field;
}

/// What has the keyboard in a window once it opens: the topmost, then
/// leftmost, field that can be typed in, unless the window names one.
static void firstFields(void) {
    for (int named = 0; named < 2; named++) {
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        window.releasedWhenClosed = NO;
        field(window, [NSTextField wrappingLabelWithString:@"Read"], @"selectable", 10, 170);
        field(window, [NSTextField textFieldWithString:@""], @"disabled", 10, 140).enabled = NO;
        field(window, [NSTextField textFieldWithString:@""], @"hidden", 10, 110).hidden = YES;
        NSTextField *lower = field(window, [NSTextField textFieldWithString:@""], @"lower", 10, 20);
        field(window, [NSTextField textFieldWithString:@""], @"right", 150, 60);
        field(window, [NSSecureTextField new], @"left", 10, 60);
        if (named) window.initialFirstResponder = lower;
        [window orderFront:nil];
        [window becomeKeyWindow];
        NSResponder *first = window.firstResponder;
        if ([first isKindOfClass:NSTextView.class]) first = (NSResponder *)((NSTextView *)first).delegate;
        printf("opens in: %s\n", [first isKindOfClass:NSView.class] ? ((NSView *)first).identifier.UTF8String : "nothing");
        [window resignKeyWindow];
        [window orderOut:nil];
    }
}

@interface Porter : NSWindowController
@end
@implementation Porter
- (NSString *)windowNibName { return @"Nowhere"; }
- (void)loadWindow {
    printf("loading; ");
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
}
@end

/// The window a document's sheets go on: its first controller's, loaded if need be.
static void documentWindows(void) {
    NSDocument *document = [NSDocument new];
    printf("no controllers: window %d\n", document.windowForSheet != nil);
    for (int count = 0; count < 2; count++) [document addWindowController:[Porter new]];
    NSArray<NSWindowController *> *controllers = document.windowControllers;
    (void)controllers[1].window;
    printf("second loaded %d, first %d\n", controllers[1].windowLoaded, controllers[0].windowLoaded);
    NSWindow *window = document.windowForSheet;
    printf("for sheets: the first's %d, loaded %d, again the same %d\n", window == controllers[0].window, controllers[0].windowLoaded,
           window == document.windowForSheet);
}

extern NSString *NSLocalizedFileSizeDescription(long long, NSNumberFormatter *, unsigned);

/// What a program that keeps a password calls: who may use it, and the
/// passwords of Wi-Fi networks, here of one that isn't known.
static void passwords(void) {
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW);
    void *wifi = dlopen("/System/Library/Frameworks/CoreWLAN.framework/CoreWLAN", RTLD_NOW);
    int (*group)(const char *, void *, CFTypeRef *) = dlsym(security, "SecTrustedApplicationCreateApplicationGroup");
    int (*create)(CFStringRef, CFArrayRef, CFTypeRef *) = dlsym(security, "SecAccessCreate");
    CFTypeID (*groupType)(void) = dlsym(security, "SecTrustedApplicationGetTypeID"), (*accessType)(void) = dlsym(security, "SecAccessGetTypeID");
    CFTypeRef application = NULL, access = NULL;
    printf("group: %d", group("AirPort", NULL, &application));
    printf(", its type %d\n", application && CFGetTypeID(application) == groupType());
    printf("access: %d", create(CFSTR("Password"), (__bridge CFArrayRef)@[(__bridge id)application], &access));
    printf(", its type %d, no name %d, no result %d\n", access && CFGetTypeID(access) == accessType(), create(NULL, NULL, &access),
           create(CFSTR("Password"), NULL, NULL));
    int (*find)(NSInteger, NSData *, NSString **) = dlsym(wifi, "CWKeychainFindWiFiPassword");
    int (*delete)(NSInteger, NSData *) = dlsym(wifi, "CWKeychainDeleteWiFiPassword");
    NSData *network = [@"no such network" dataUsingEncoding:NSUTF8StringEncoding];
    printf("Wi-Fi password: %d, nowhere %d, of nothing %d, deleted %d\n", find(2, network, NULL), find(0, network, NULL), find(2, nil, NULL),
           delete(2, network));
    long long sizes[] = {0, 1, 999, 1500, 123456789, 500107862016, 1999390000000};
    for (int i = 0; i < 7; i++)
        printf("%s = %s + %s\n", NSLocalizedFileSizeDescription(sizes[i], nil, 0).UTF8String,
               NSLocalizedFileSizeDescription(sizes[i], nil, 0x20000000).UTF8String, NSLocalizedFileSizeDescription(sizes[i], nil, 0x40000000).UTF8String);
}

/// A controller whose -init names its nib, as a nib's own objects are made.
@interface Lobby : NSWindowController
@end
@implementation Lobby
- (instancetype)init { return [super initWithWindowNibName:@"Nowhere"]; }
@end

/// One held before it is initialized is still held after, each time.
static void controllers(void) {
    for (int count = 1; count <= 3; count++) {
        Lobby *allocated = [Lobby alloc];
        CFTypeRef held = CFBridgingRetain(allocated);
        Lobby *lobby = [allocated init];
        long before = CFGetRetainCount(held);
        CFRelease(held);
        printf("controller %d: the same %d, held %d, nib %s\n", count, lobby == allocated, before > 2,
               lobby.windowNibName.UTF8String);
    }
}

static void contentViews(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:YES];
    NSView *first = window.contentView, *second = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    printf("the first view is in: %d\n", first.window == window);
    window.contentView = second;
    printf("then out: %d, %d, the second in: %d, filling %s\n", first.superview == nil, first.window == nil, second.window == window,
           NSStringFromSize(second.frame.size).UTF8String);
}
#else
static void prompts(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"" message:@"A message" preferredStyle:UIAlertControllerStyleAlert];
    printf("fields before: %lu\n", (unsigned long)alert.textFields.count);
    __block UITextField *handed = nil;
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Password";
        field.secureTextEntry = YES;
        handed = field;
    }];
    printf("set up at once: %d\n", handed != nil);
    [alert addTextFieldWithConfigurationHandler:nil];
    UITextField *first = alert.textFields.firstObject, *second = alert.textFields.lastObject;
    printf("fields: %lu, the first is the handler's: %d, %s, secure %d\n", (unsigned long)alert.textFields.count, first == handed,
           first.placeholder.UTF8String, first.secureTextEntry);
    printf("the second: %s, secure %d, text '%s'\n", second.placeholder.UTF8String ?: "no placeholder", second.secureTextEntry, second.text.UTF8String);
}

static void cells(void) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    printf("editing accessory: %ld, view %d\n", (long)cell.editingAccessoryType, cell.editingAccessoryView != nil);
    cell.editingAccessoryType = UITableViewCellAccessoryDisclosureIndicator;
    UIView *view = [UIView new];
    cell.editingAccessoryView = view;
    printf("set: %ld, the view %d, the plain one %ld\n", (long)cell.editingAccessoryType, cell.editingAccessoryView == view, (long)cell.accessoryType);
}
#endif

int main(void) {
    @autoreleasepool {
        transformers();
#if TARGET_OS_OSX
        [NSApplication sharedApplication];
        menus();
        popUps();
        contentViews();
    controllers();
    secureFields();
    firstFields();
    passwords();
    documentWindows();
    NSMenu *bar = [[NSMenu alloc] initWithTitle:@"Main"];
    [bar addItemWithTitle:@"Bellhop" action:nil keyEquivalent:@""].submenu = [[NSMenu alloc] initWithTitle:@"Bellhop"];
    NSApp.mainMenu = bar;
    fits(750);
    fits(499);
#else
        prompts();
        cells();
#endif
    }
    return 0;
}
