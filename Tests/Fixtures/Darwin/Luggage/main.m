// How AppKit and UIKit look for a view by its tag: which views they ask for
// their tag, with an overridden -tag, an overridden -viewWithTag:, and -tag
// replaced on every view, as an app does that gives AppKit's views tags. The
// program is built for both kinds of app.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#define View NSView
#define Text NSTextView
#define Button NSButton
#else
#import <UIKit/UIKit.h>
#define View UIView
#define Text UITextView
#define Button UIButton
#endif

static NSMutableString *asked;

// A view with a tag of its own, that says when it is asked.
@interface Tagged : View
@property (copy) NSString *name;
@property NSInteger own;
@end
@implementation Tagged
- (NSInteger)tag { [asked appendFormat:@" %@", self.name]; return self.own; }
@end

// A view that says when it is asked to look.
@interface Looker : Tagged
@property BOOL hides;
@end
@implementation Looker
- (View *)viewWithTag:(NSInteger)tag {
    [asked appendFormat:@" (%@ looks)", self.name];
    return self.hides ? nil : [super viewWithTag:tag];
}
@end

static Tagged *make(Class cls, NSString *name, NSInteger tag) {
    Tagged *view = [[cls alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
    view.name = name;
    view.own = tag;
    return view;
}

static void look(const char *title, View *root, NSInteger tag) {
    asked = [NSMutableString string];
    View *found = [root viewWithTag:tag];
    NSString *asking = asked;
    printf("%s, %ld: %s, asked%s\n", title, (long)tag, found == nil ? "none" : [found isKindOfClass:Tagged.class] ? [(Tagged *)found name].UTF8String : "another",
           asking.length ? asking.UTF8String : " none");
}

static char key;

@interface View (Replaced)
- (NSInteger)replacedTag;
@end
@implementation View (Replaced)
- (NSInteger)replacedTag {
    NSNumber *number = objc_getAssociatedObject(self, &key);
    return number ? number.integerValue : [self replacedTag];
}
@end

int main(void) { @autoreleasepool {
#if TARGET_OS_OSX
    [NSApplication sharedApplication];
#endif
    Tagged *root = make(Tagged.class, @"root", 1), *left = make(Tagged.class, @"left", 2), *leaf = make(Tagged.class, @"leaf", 4);
    Tagged *right = make(Tagged.class, @"right", 3), *twin = make(Tagged.class, @"twin", 4);
    [root addSubview:left];
    [left addSubview:leaf];
    [root addSubview:right];
    [right addSubview:twin];
    for (NSInteger tag = 1; tag <= 5; tag++) look("overridden tags", root, tag);

    Looker *looker = (Looker *)make(Looker.class, @"looker", 6);
    [left addSubview:looker];
    [looker addSubview:make(Tagged.class, @"inside", 7)];
    look("a view that looks itself", root, 7);
    looker.hides = YES;
    look("a view that finds nothing", root, 7);
    look("a view that finds nothing", root, 6);

    // A category's -tag, exchanged with the view's own.
    View *plain = [[View alloc] initWithFrame:CGRectMake(0, 0, 10, 10)], *middle = [[View alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
    Text *text = [[Text alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
    Button *button = [[Button alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
    [plain addSubview:middle];
    [middle addSubview:text];
    [plain addSubview:button];
    button.tag = 8;
    method_exchangeImplementations(class_getInstanceMethod(View.class, @selector(tag)), class_getInstanceMethod(View.class, @selector(replacedTag)));
    printf("text view with no tag given: %d\n", [plain viewWithTag:5] == text);
    objc_setAssociatedObject(text, &key, @5, OBJC_ASSOCIATION_RETAIN);
    printf("text view given one: %d, tag %ld\n", [plain viewWithTag:5] == text, (long)text.tag);
    printf("button with its own: %d\n", [plain viewWithTag:8] == button);
    return 0;
} }
