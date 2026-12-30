// Run in a fresh preferences container. Direct writes and controller
// writes should both notify an observer of the controller's values path.
#import <AppKit/AppKit.h>

static int count, wrongSource;
static id previous, current;
static char observationContext;

@interface FilterObserver : NSObject
@end
@implementation FilterObserver
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object
                       change:(NSDictionary *)change context:(void *)context {
    if (object != [NSUserDefaultsController sharedUserDefaultsController] ||
        ![path isEqualToString:@"values.PerryFilterMode"] || context != &observationContext)
        wrongSource = 1;
    previous = [change objectForKey:NSKeyValueChangeOldKey];
    current = [change objectForKey:NSKeyValueChangeNewKey];
    count++;
}
@end

int main(void) {
    NSUserDefaultsController *controller = [NSUserDefaultsController sharedUserDefaultsController];
    NSUserDefaults *defaults = [controller defaults];
    NSString *key = @"PerryFilterMode", *path = @"values.PerryFilterMode";
    [controller setInitialValues:[NSDictionary dictionaryWithObject:@"literal" forKey:key]];
    FilterObserver *observer = [FilterObserver new];
    [controller addObserver:observer forKeyPath:path
                    options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew
                    context:&observationContext];
    [defaults setObject:@"regex" forKey:key];
    if (count != 1 || ![previous isEqual:@"literal"] || ![current isEqual:@"regex"]) return 1;
    [controller setValue:@"exact" forKeyPath:path];
    if (count != 2 || ![previous isEqual:@"regex"] || ![current isEqual:@"exact"]) return 2;
    [defaults removeObjectForKey:key];
    if (count != 3 || ![previous isEqual:@"exact"] || ![current isEqual:@"literal"]) return 3;
    [controller removeObserver:observer forKeyPath:path];
    [defaults setObject:@"again" forKey:key];
    if (count != 3 || wrongSource) return 4;
    [defaults removeObjectForKey:key];
    return 0;
}
