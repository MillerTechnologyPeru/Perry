// What an app's controllers count on from the kit around them: a value
// transformer made from a class of the name asked for, and on a Mac, menu
// items whose enabled state is bound, a pop-up button with no arrow, and a
// content view that takes the place of another. On iOS, an alert's text
// fields and a cell's accessories while it is edited.

#import <dlfcn.h>
#import <Foundation/Foundation.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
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

/// What controls are bound to.
@interface Ledger : NSObject
@property (strong) NSArray *names, *things, *rows;
@property NSInteger index, tag;
@property (strong) id object, value, text, total;
@property BOOL first, second;
@property (strong) NSNumber *maybe;
@property (strong) NSString *tab;
@end
@implementation Ledger
@end

@interface Capitals : NSValueTransformer
@end
@implementation Capitals
+ (Class)transformedValueClass { return NSString.class; }
+ (BOOL)allowsReverseTransformation { return NO; }
- (id)transformedValue:(id)value {
    if ([value isKindOfClass:NSArray.class]) return [NSString stringWithFormat:@"<array of %lu>", (unsigned long)((NSArray *)value).count];
    return value ? [[value description] uppercaseString] : @"(none)";
}
@end

@interface Exclaimer : NSValueTransformer
@end
@implementation Exclaimer
- (id)transformedValue:(id)value {
    NSMutableArray *all = [NSMutableArray array];
    for (id each in value) [all addObject:[NSString stringWithFormat:@"%@!", each]];
    return all;
}
@end

static NSPopUpButton *popUp(NSArray *titles) {
    NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 30) pullsDown:NO];
    [button addItemsWithTitles:titles];
    for (NSInteger index = 0; index < button.numberOfItems; index++) [button itemAtIndex:index].tag = 10 * index;
    return button;
}

static void reportItems(const char *label, NSPopUpButton *button) {
    printf("%s:", label);
    for (NSMenuItem *item in button.itemArray) {
        printf(" [%s %s %ld]", item.title.UTF8String, [item.representedObject description].UTF8String ?: "-", (long)item.tag);
    }
    printf(" selected %ld\n", (long)button.indexOfSelectedItem);
}

static void boundPopUps(void) {
    Ledger *ledger = [Ledger new];
    ledger.names = @[ @"one", @"two", @"three" ];
    ledger.index = 1;
    NSPopUpButton *button = popUp(@[ @"old", @"older" ]);
    [button bind:@"selectedIndex" toObject:ledger withKeyPath:@"index" options:nil];
    [button bind:@"contentValues" toObject:ledger withKeyPath:@"names" options:nil];
    reportItems("values", button);
    ledger.index = 2;
    reportItems("index 2", button);
    ledger.names = @[ @"x", @"x" ];
    reportItems("fewer", button);
    ledger.index = 0;
    reportItems("index 0", button);
    ledger.names = nil;
    reportItems("no values", button);

    ledger.things = @[ @"1", @"2", @"3" ];
    ledger.object = @"2";
    button = popUp(@[]);
    [button bind:@"content" toObject:ledger withKeyPath:@"things" options:nil];
    reportItems("content", button);
    [button bind:@"contentObjects" toObject:ledger withKeyPath:@"things" options:nil];
    [button bind:@"contentValues" toObject:ledger withKeyPath:@"things.description" options:nil];
    [button bind:@"selectedObject" toObject:ledger withKeyPath:@"object" options:nil];
    printf("objects: selected %ld", (long)button.indexOfSelectedItem);
    ledger.object = @"3";
    printf(", then %ld", (long)button.indexOfSelectedItem);
    ledger.object = @"9";
    printf(", one it lacks %ld %s", (long)button.indexOfSelectedItem, button.titleOfSelectedItem.UTF8String);
    ledger.object = nil;
    printf(", none %ld %s\n", (long)button.indexOfSelectedItem, button.titleOfSelectedItem.UTF8String);

    ledger.value = @"B";
    button = popUp(@[ @"A", @"B", @"C" ]);
    [button bind:@"selectedValue" toObject:ledger withKeyPath:@"value" options:nil];
    reportItems("value B", button);
    ledger.value = @"Z";
    reportItems("value Z", button);
    ledger.value = @"C";
    reportItems("value C", button);

    ledger.tag = 20;
    button = popUp(@[ @"A", @"B", @"C" ]);
    [button bind:@"selectedTag" toObject:ledger withKeyPath:@"tag" options:nil];
    printf("tag 20: %ld", (long)button.indexOfSelectedItem);
    ledger.tag = 99;
    printf(", 99: %ld of %ld", (long)button.indexOfSelectedItem, (long)button.numberOfItems);
    ledger.tag = 10;
    printf(", 10: %ld of %ld\n", (long)button.indexOfSelectedItem, (long)button.numberOfItems);

    NSComboBox *combo = [[NSComboBox alloc] initWithFrame:NSMakeRect(0, 0, 200, 26)];
    combo.stringValue = @"mine";
    [combo bind:@"contentValues" toObject:ledger withKeyPath:@"things" options:@{ NSValueTransformerBindingOption : [Exclaimer new] }];
    printf("combo box: %s, text %s\n", [combo.objectValues componentsJoinedByString:@" "].UTF8String, combo.stringValue.UTF8String);
}

/// A nib writes -1 for a placeholder that isn't set, which counts as yes.
static void boundConditions(void) {
    Ledger *ledger = [Ledger new];
    NSDictionary *options = @{ NSNullPlaceholderBindingOption : @-1 };
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
    ledger.first = YES;
    [button bind:@"enabled" toObject:ledger withKeyPath:@"first" options:nil];
    printf("enabled: %d", button.enabled);
    [button bind:@"enabled2" toObject:ledger withKeyPath:@"second" options:options];
    printf(", and no %d", button.enabled);
    ledger.second = YES;
    printf(", both %d", button.enabled);
    [button bind:@"enabled3" toObject:ledger withKeyPath:@"maybe" options:options];
    printf(", and nothing %d", button.enabled);
    ledger.maybe = @NO;
    printf(", and no %d\n", button.enabled);
    ledger.first = ledger.second = NO;
    [button bind:@"hidden" toObject:ledger withKeyPath:@"first" options:nil];
    [button bind:@"hidden2" toObject:ledger withKeyPath:@"second" options:options];
    printf("hidden: neither %d", button.hidden);
    ledger.second = YES;
    printf(", second %d", button.hidden);
    ledger.second = NO;
    ledger.maybe = nil;
    [button bind:@"hidden3" toObject:ledger withKeyPath:@"maybe" options:options];
    printf(", nothing %d\n", button.hidden);
}

static void boundTabsAndText(void) {
    Ledger *ledger = [Ledger new];
    NSTabView *tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    for (NSString *name in @[ @"u", @"v", @"w" ]) {
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:name];
        item.label = [name stringByAppendingString:@" tab"];
        [tabs addTabViewItem:item];
    }
    ledger.tab = @"v";
    [tabs bind:@"selectedIdentifier" toObject:ledger withKeyPath:@"tab" options:nil];
    printf("tab: %s", [tabs.selectedTabViewItem.identifier UTF8String]);
    ledger.tab = @"none of them";
    printf(", one it lacks %s", [tabs.selectedTabViewItem.identifier UTF8String]);
    ledger.tab = nil;
    printf(", nothing %s", [tabs.selectedTabViewItem.identifier UTF8String]);
    [tabs selectTabViewItemAtIndex:2];
    printf(", chosen %s", ledger.tab.UTF8String);
    [tabs unbind:@"selectedIdentifier"];
    ledger.value = @"u tab";
    [tabs bind:@"selectedLabel" toObject:ledger withKeyPath:@"value" options:nil];
    printf(", by label %s\n", [tabs.selectedTabViewItem.identifier UTF8String]);

    NSString *pattern = @"%{value1}@ of %{value2}@.";
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)];
    ledger.text = @"12";
    ledger.total = @5;
    [field bind:@"displayPatternValue1" toObject:ledger withKeyPath:@"text" options:@{ NSDisplayPatternBindingOption : pattern }];
    printf("pattern: %s", field.stringValue.UTF8String);
    [field bind:@"displayPatternValue2" toObject:ledger withKeyPath:@"total"
        options:@{ NSDisplayPatternBindingOption : pattern, NSNullPlaceholderBindingOption : @"none" }];
    printf(" %s", field.stringValue.UTF8String);
    ledger.total = nil;
    printf(" %s", field.stringValue.UTF8String);
    ledger.text = nil;
    printf(" %s\n", field.stringValue.UTF8String);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    ledger.text = @"Base";
    [window bind:@"displayPatternTitle1" toObject:ledger withKeyPath:@"text" options:@{ NSDisplayPatternBindingOption : @"%{title1}@" }];
    printf("title: %s; %s %s %s %s %s\n", window.title.UTF8String, NSDisplayPatternTitleBinding.UTF8String, NSDisplayPatternValueBinding.UTF8String,
           NSContentObjectsBinding.UTF8String, NSSelectedIdentifierBinding.UTF8String, NSSelectedLabelBinding.UTF8String);
}

static void reportRows(const char *label, NSTableView *table) {
    printf("%s: %ld rows:", label, (long)table.numberOfRows);
    for (NSInteger row = 0; row < table.numberOfRows; row++) {
        printf(" |");
        for (NSInteger column = 0; column < table.numberOfColumns; column++) {
            printf(" %s", ((NSCell *)[table preparedCellAtColumn:column row:row]).stringValue.UTF8String);
        }
    }
    printf("; selected %ld\n", (long)table.selectedRow);
}

/// Columns bound to keys of an array controller's objects: each row's is
/// transformed by itself, and the table's selection is the controller's.
static void boundColumns(void) {
    Ledger *ledger = [Ledger new];
    ledger.rows = @[ [@{ @"name" : @"ann", @"kind" : @"x" } mutableCopy], [@{ @"name" : @"bob" } mutableCopy],
                     [@{ @"name" : @"cy", @"kind" : @"z" } mutableCopy] ];
    NSArrayController *controller = [NSArrayController new];
    printf("empty: can add %d, remove %d\n", controller.canAdd, controller.canRemove);
    [controller bind:@"contentArray" toObject:ledger withKeyPath:@"rows" options:nil];
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    for (NSString *key in @[ @"name", @"kind" ]) [table addTableColumn:[[NSTableColumn alloc] initWithIdentifier:key]];
    [table.tableColumns[0] bind:@"value" toObject:controller withKeyPath:@"arrangedObjects.name" options:nil];
    [table.tableColumns[1] bind:@"value" toObject:controller withKeyPath:@"arrangedObjects.kind"
                        options:@{ NSValueTransformerBindingOption : [Capitals new] }];
    reportRows("bound", table);
    controller.selectionIndex = 2;
    reportRows("controller selects", table);
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
    printf("table selects: controller has %lu\n", (unsigned long)controller.selectionIndex);
    [ledger.rows[0] setValue:@"changed" forKey:@"name"];
    ledger.rows = [ledger.rows subarrayWithRange:NSMakeRange(0, 2)];
    reportRows("fewer", table);
    ledger.rows = @[ ledger.rows[1] ];
    printf("the same object: %lu, can remove %d", (unsigned long)controller.selectionIndex, controller.canRemove);
    controller.selectionIndexes = [NSIndexSet indexSet];
    printf(", none selected %d\n", controller.canRemove);
    printf("bound too: content %d, selection %d\n", [table infoForBinding:@"content"] != nil, [table infoForBinding:@"selectionIndexes"] != nil);
}

static void textAndPaths(void) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    printf("tightening: %g", style.tighteningFactorForTruncation);
    style.tighteningFactorForTruncation = 0.25;
    printf(", set %g\n", ((NSParagraphStyle *)[style copy]).tighteningFactorForTruncation);
    NSBezierPath *path = [NSBezierPath bezierPath];
    NSPoint points[] = { { 1, 2 }, { 3, 4 }, { 5, 0 } };
    [path appendBezierPathWithPoints:points count:3];
    printf("points: %ld elements in %s", (long)path.elementCount, NSStringFromRect(path.bounds).UTF8String);
    [path appendBezierPathWithPoints:points count:2];
    printf(", then %ld, the 4th %lu\n", (long)path.elementCount, (unsigned long)[path elementAtIndex:3]);
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    view.string = @"hello";
    [view setTextColor:NSColor.redColor range:NSMakeRange(1, 2)];
    [view setFont:[NSFont systemFontOfSize:30] range:NSMakeRange(0, 1)];
    NSRange range;
    NSColor *color = [view.textStorage attribute:NSForegroundColorAttributeName atIndex:1 effectiveRange:&range];
    printf("text: red %d at %s, size %g\n", [color isEqual:NSColor.redColor], NSStringFromRange(range).UTF8String,
           ((NSFont *)[view.textStorage attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL]).pointSize);
}

/// A page that follows from another key, and what has it.
@interface Chapter : NSObject
@property NSInteger mode;
@property (readonly) NSInteger page;
@end
@implementation Chapter
+ (NSSet *)keyPathsForValuesAffectingPage { return [NSSet setWithObjects:@"self.mode", nil]; }
- (NSInteger)page { return self.mode == 7 ? 1 : 0; }
@end

@interface Book : NSObject
@property (strong) Chapter *chapter;
@end
@implementation Book
@end

/// Tab views, one within another's tab, bound to a key that depends on
/// another, with the object at the path's start given as self.
static void boundDependents(void) {
    Book *book = [Book new];
    book.chapter = [Chapter new];
    NSMutableArray<NSTabView *> *all = [NSMutableArray array];
    for (int count = 0; count < 3; count++) {
        NSTabView *tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
        for (NSString *name in @[ @"1", @"2" ]) {
            NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:name];
            item.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
            [tabs addTabViewItem:item];
        }
        [all.lastObject.tabViewItems[0].view addSubview:tabs];
        [tabs bind:@"selectedIndex" toObject:book withKeyPath:@"self.chapter.page" options:nil];
        [all addObject:tabs];
    }
    NSPopUpButton *button = popUp(@[ @"A", @"B" ]);
    [button itemAtIndex:1].tag = 7;
    [button bind:@"selectedTag" toObject:book withKeyPath:@"self.chapter.mode" options:nil];
    for (NSNumber *mode in @[ @0, @7, @3, @7 ]) {
        book.chapter.mode = mode.integerValue;
        printf("mode %ld:", (long)book.chapter.mode);
        for (NSTabView *tabs in all) printf(" %s", [tabs.selectedTabViewItem.identifier UTF8String]);
        printf(", item %ld\n", (long)button.indexOfSelectedItem);
    }
}

/// A pop-up button's menu, whose items without an action are the button's,
/// and those of a menu two buttons share the last one's.
static void ownMenus(void) {
    NSMenu *menu = [NSMenu new];
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"one" action:nil keyEquivalent:@""]];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"two" action:nil keyEquivalent:@""]];
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"own" action:NSSelectorFromString(@"nothing:") keyEquivalent:@""]];
    NSPopUpButton *first = popUp(@[]), *second = popUp(@[]);
    void (^show)(NSString *) = ^(NSString *when) {
        [menu update];
        printf("%s:", when.UTF8String);
        for (NSMenuItem *item in menu.itemArray) {
            printf(" %d%s%s", item.enabled, item.target == first.cell ? "a" : item.target == second.cell ? "b" : "-", item.action ? "!" : "");
        }
        printf("\n");
    };
    show(@"alone");
    first.menu = menu;
    show(@"first");
    second.menu = menu;
    show(@"shared");
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"added" action:nil keyEquivalent:@""]];
    show(@"added");
}

/// An item added to a pop-up's menu chooses for the button, also when the menu
/// came from an archive or is the one a new cell makes.
static void reportAdded(const char *label, NSMenu *menu) {
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"added" action:nil keyEquivalent:@""]];
    [menu update];
    for (NSMenuItem *item in menu.itemArray) {
        printf("%s %s: action %s, enabled %d\n", label, item.title.UTF8String,
               item.action ? sel_getName(item.action) : "none", item.enabled);
    }
}

/// What an interface file holds of a pop-up with no items yet.
@interface ArchivedMenu : NSObject <NSCoding>
@end
@implementation ArchivedMenu
- (instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:@"OtherViews" forKey:@"NSTitle"];
    [coder encodeObject:[NSMutableArray array] forKey:@"NSMenuItems"];
}
@end
@interface ArchivedPopUpCell : NSObject <NSCoding>
@end
@implementation ArchivedPopUpCell
- (instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:@"" forKey:@"NSContents"];
    [coder encodeObject:[ArchivedMenu new] forKey:@"NSMenu"];
    [coder encodeInteger:-1 forKey:@"NSSelectedIndex"];
}
@end

static void menusFromArchives(void) {
    NSKeyedArchiver *writer = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
    [writer setClassName:@"NSMenu" forClass:ArchivedMenu.class];
    [writer setClassName:@"NSPopUpButtonCell" forClass:ArchivedPopUpCell.class];
    [writer encodeObject:[ArchivedPopUpCell new] forKey:NSKeyedArchiveRootObjectKey];
    NSKeyedUnarchiver *reader = [[NSKeyedUnarchiver alloc] initForReadingFromData:writer.encodedData error:NULL];
    reader.requiresSecureCoding = NO;
    NSPopUpButtonCell *cell = [reader decodeObjectForKey:NSKeyedArchiveRootObjectKey];
    reportAdded("archived", cell.menu);
    reportAdded("new", [[NSPopUpButtonCell alloc] initTextCell:@"" pullsDown:NO].menu);
}

@interface FleetingField : NSTextField
@end
@implementation FleetingField
- (void)dealloc { printf("field gone; "); }
@end

@interface RowViews : NSObject <NSTableViewDelegate>
@end
@implementation RowViews
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    return [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 50, 17)];
}
@end

/// Popovers: which side of what they point at their content is on, and
/// their windows.
static void popovers(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 300, 300, 300) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    [window orderFront:nil];
    NSView *anchor = [[NSView alloc] initWithFrame:NSMakeRect(120, 130, 60, 40)];
    [window.contentView addSubview:anchor];
    for (NSInteger edge = 0; edge < 5; edge++) {
        NSViewController *controller = [NSViewController new];
        controller.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 120, 90)];
        NSPopover *popover = [NSPopover new];
        popover.animates = NO;
        popover.contentViewController = controller;
        // Its size until it's shown is the one set; one with no width is none.
        if (edge == 1) popover.contentSize = NSMakeSize(0, -40);
        printf("popover %ld: size %s; ", (long)edge, NSStringFromSize(popover.contentSize).UTF8String);
        // The last where the screen has no room for it.
        if (edge == 4) [window setFrameOrigin:NSMakePoint(NSMaxX(NSScreen.mainScreen.visibleFrame) - 220, 300)];
        [popover showRelativeToRect:NSZeroRect ofView:anchor preferredEdge:edge == 4 ? NSRectEdgeMaxX : (NSRectEdge)edge];
        NSWindow *shown = controller.view.window;
        NSRect content = [shown convertRectToScreen:[controller.view convertRect:controller.view.bounds toView:nil]];
        NSRect target = [window convertRectToScreen:[anchor convertRect:anchor.bounds toView:nil]];
        printf("shown %d with %s, content at %s of its target, %s in its window of %s, its content view %d, %s in %s, of the window %d, opaque %d\n",
               popover.shown, NSStringFromSize(popover.contentSize).UTF8String, NSStringFromPoint(NSMakePoint(content.origin.x - target.origin.x, content.origin.y - target.origin.y)).UTF8String,
               NSStringFromRect(controller.view.frame).UTF8String, NSStringFromSize(shown.frame.size).UTF8String, shown.contentView == controller.view,
               NSStringFromClass(controller.view.superview.class).UTF8String, NSStringFromClass(shown.class).UTF8String,
               shown.parentWindow == window, shown.opaque);
        popover.contentSize = NSMakeSize(100, 60);
        content = [shown convertRectToScreen:[controller.view convertRect:controller.view.bounds toView:nil]];
        printf("  resized: %s at %s\n", NSStringFromSize(controller.view.frame.size).UTF8String,
               NSStringFromPoint(NSMakePoint(content.origin.x - target.origin.x, content.origin.y - target.origin.y)).UTF8String);
        [popover close];
        printf("  closed: shown %d\n", popover.shown);
    }
    [window close];
}

/// A control's bindings go with it; a row's view is given the row's whole
/// object, whatever key its column is bound to.
static void boundViews(void) {
    Ledger *ledger = [Ledger new];
    ledger.text = @"first";
    @autoreleasepool {
        FleetingField *field = [[FleetingField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
        [field bind:@"value" toObject:ledger withKeyPath:@"text" options:nil];
        printf("%s; ", field.stringValue.UTF8String);
    }
    ledger.text = @"second";
    printf("changed after it\n");

    NSArrayController *controller = [NSArrayController new];
    controller.content = @[ @{ @"name" : @"ann" } ];
    RowViews *delegate = [RowViews new];
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    [table addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"name"]];
    table.delegate = delegate;
    [table.tableColumns[0] bind:@"value" toObject:controller withKeyPath:@"arrangedObjects.name" options:nil];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    scroll.documentView = table;
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    window.contentView = scroll;
    [window display];
    NSTableCellView *view = [table viewAtColumn:0 row:0 makeIfNecessary:YES];
    printf("row's view: %s\n", [[view.objectValue valueForKey:@"name"] UTF8String]);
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

/// Private, and what iTunes calls on its main window.
@interface NSWindow (ShadowStyle)
@property NSUInteger shadowStyle;
@end

/// A shadow style is kept as it is, and doesn't turn the shadow on or off.
static void shadows(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:YES];
    window.releasedWhenClosed = NO;
    printf("shadow %d, style %lu\n", window.hasShadow, (unsigned long)window.shadowStyle);
    window.shadowStyle = 0x30;
    printf("set: shadow %d, style %lu\n", window.hasShadow, (unsigned long)window.shadowStyle);
    window.hasShadow = NO;
    printf("without: shadow %d, style %lu\n", window.hasShadow, (unsigned long)window.shadowStyle);
    window.shadowStyle = 2;
    printf("set again: shadow %d, style %lu\n", window.hasShadow, (unsigned long)window.shadowStyle);
}

/// A view that scrolls itself (iTunes 12's) copies what it drew, and moves
/// what is waiting to be drawn with it.
static void selfScrollingViews(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered defer:YES];
    window.releasedWhenClosed = NO;
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    window.contentView = view;
    [view scrollRect:NSMakeRect(0, 20, 200, 80) by:NSMakeSize(0, -20)];
    [view translateRectsNeedingDisplayInRect:NSMakeRect(0, 20, 200, 80) by:NSMakeSize(0, -20)];
    printf("scrolled itself\n");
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

#if TARGET_OS_OSX
/// A removed layer goes at once on a Mac, drawn or not. (On iOS one that
/// has been drawn stays until the run loop's turn ends, which a Mac app
/// can't show.)
@interface FleetingLayer : CALayer
@end
@implementation FleetingLayer
- (void)dealloc { printf("%s gone; ", self.name.UTF8String); }
@end

static void removedLayers(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 300, 80, 80) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 80, 80)];
    view.wantsLayer = YES;
    window.contentView = view;
    [window orderFront:nil];
    CALayer *loose = [CALayer new];
    __block FleetingLayer *shown = [FleetingLayer new], *hidden = [FleetingLayer new];
    shown.name = @"drawn";
    hidden.name = @"never drawn";
    shown.frame = CGRectMake(0, 0, 20, 20);
    shown.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
    [view.layer addSublayer:shown];
    [loose addSublayer:hidden];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        [shown removeFromSuperlayer];
        [hidden removeFromSuperlayer];
        shown = nil;
        hidden = nil;
        printf("removed; ");
        [CATransaction begin];
        [CATransaction commit];
        printf("committed; ");
        dispatch_async(dispatch_get_main_queue(), ^{
            printf("next turn\n");
            done = YES;
        });
    });
    while (!done) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    [window close];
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
        shadows();
        selfScrollingViews();
    controllers();
    secureFields();
    firstFields();
    passwords();
    documentWindows();
    boundPopUps();
    boundConditions();
    boundTabsAndText();
    boundColumns();
    boundDependents();
    ownMenus();
    menusFromArchives();
    popovers();
    boundViews();
    textAndPaths();
    NSMenu *bar = [[NSMenu alloc] initWithTitle:@"Main"];
    [bar addItemWithTitle:@"Bellhop" action:nil keyEquivalent:@""].submenu = [[NSMenu alloc] initWithTitle:@"Bellhop"];
    NSApp.mainMenu = bar;
    fits(750);
    fits(499);
        removedLayers();
#else
        prompts();
        cells();
#endif
    }
    return 0;
}
