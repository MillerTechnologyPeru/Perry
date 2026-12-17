// Foghorn: MobileWiFi, as AirPort Utility for iOS uses it, against a fake
// NetworkManager on a private D-Bus
// (Tests/Fixtures/networkmanager/fake-networkmanager.py). macOS has no
// MobileWiFi, so there is no reference.

#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef const void *Ref;
typedef void (*Scanned)(Ref device, CFArrayRef networks, int error, void *context);

static struct {
    Ref (*managerCreate)(CFAllocatorRef, int);
    void (*schedule)(Ref, CFRunLoopRef, CFStringRef);
    void (*unschedule)(Ref, CFRunLoopRef, CFStringRef);
    CFArrayRef (*copyDevices)(Ref);
    CFArrayRef (*copyNetworks)(Ref);
    Boolean (*setPower)(Ref, Boolean);
    CFStringRef (*interfaceName)(Ref);
    Boolean (*power)(Ref);
    Ref (*currentNetwork)(Ref);
    int (*scan)(Ref, CFDictionaryRef, Scanned, void *);
    void (*scanCancel)(Ref);
    int (*associate)(Ref, Ref, void *, void *);
    Ref (*networkCreate)(CFAllocatorRef, CFDictionaryRef);
    CFDictionaryRef (*copyRecord)(Ref);
    CFStringRef (*ssid)(Ref);
    Boolean (*requiresPassword)(Ref);
    CFStringRef (*copyPassword)(Ref);
    Boolean (*setPassword)(Ref, CFStringRef);
    void (*removePassword)(Ref);
    CFDateRef (*date)(Ref, int);
    void (*setDate)(Ref, int, CFDateRef);
} wifi;

static BOOL load(void) {
    void *library = dlopen("/System/Library/PrivateFrameworks/MobileWiFi.framework/MobileWiFi", RTLD_NOW);
    const char *names[] = {
        "WiFiManagerClientCreate", "WiFiManagerClientScheduleWithRunLoop", "WiFiManagerClientUnscheduleFromRunLoop", "WiFiManagerClientCopyDevices",
        "WiFiManagerClientCopyNetworks", "WiFiManagerClientSetPower", "WiFiDeviceClientGetInterfaceName", "WiFiDeviceClientGetPower",
        "WiFiDeviceClientCopyCurrentNetwork", "WiFiDeviceClientScanAsync", "WiFiDeviceClientScanCancel", "WiFiDeviceClientAssociateAsync",
        "WiFiNetworkCreate", "WiFiNetworkCopyRecord", "WiFiNetworkGetSSID", "WiFiNetworkRequiresPassword", "WiFiNetworkCopyPassword",
        "WiFiNetworkSetPassword", "WiFiNetworkRemovePassword", "WiFiNetworkGetAssociationDate", "WiFiNetworkSetAssociationDate",
    };
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        ((void **)&wifi)[i] = library ? dlsym(library, names[i]) : NULL;
        if (!((void **)&wifi)[i]) return printf("no %s\n", names[i]), NO;
    }
    return YES;
}

static NSString *suites(NSDictionary *record, NSString *name) {
    NSDictionary *element = record[[name stringByAppendingString:@"_IE"]];
    if (!element) return @"none";
    NSString *key = [@"IE_KEY_" stringByAppendingString:name];
    return [NSString stringWithFormat:@"group %@ pair %@ keys %@", element[[key stringByAppendingString:@"_MCIPHER"]],
                                      [element[[key stringByAppendingString:@"_UCIPHERS"]] componentsJoinedByString:@","],
                                      [element[[key stringByAppendingString:@"_AUTHSELS"]] componentsJoinedByString:@","]];
}

static void show(Ref network) {
    NSDictionary *record = CFBridgingRelease(wifi.copyRecord(network));
    printf("  %s %s channel %s RSSI %s mode %s password %d, RSN %s, WPA %s\n", [(__bridge NSString *)wifi.ssid(network) UTF8String], [record[@"BSSID"] UTF8String],
           [record[@"CHANNEL"] description].UTF8String, [record[@"RSSI"] description].UTF8String, [record[@"AP_MODE"] description].UTF8String,
           wifi.requiresPassword(network), suites(record, @"RSN").UTF8String, suites(record, @"WPA").UTF8String);
}

typedef struct { dispatch_semaphore_t done; int calls; } Wait;

static void scanned(Ref device, CFArrayRef networks, int error, void *context) {
    Wait *wait = context;
    wait->calls++;
    printf("scanned %s on the main thread %d, error %d, networks %ld\n", [(__bridge NSString *)wifi.interfaceName(device) UTF8String], NSThread.isMainThread, error,
           networks ? (long)CFArrayGetCount(networks) : -1);
    for (id network in (__bridge NSArray *)networks) show((__bridge Ref)network);
    dispatch_semaphore_signal(wait->done);
}

/// A scan from another thread, which waits with no limit.
static void scan(Ref device, NSDictionary *options, BOOL cancel) {
    Wait wait = {dispatch_semaphore_create(0), 0}, *state = &wait;
    __block BOOL finished = NO;
    [NSThread detachNewThreadWithBlock:^{
        int started = wifi.scan(device, (__bridge CFDictionaryRef)options, scanned, state);
        if (started) printf("scan refused %d\n", started);
        if (cancel) wifi.scanCancel(device);
        if (!started) dispatch_semaphore_wait(state->done, DISPATCH_TIME_FOREVER);
        dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
    }];
    while (!finished) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    // A cancelled scan must not call back again when NetworkManager finishes.
    if (cancel) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
    printf("callbacks %d\n", wait.calls);
}

static void networks(void) {
    Ref network = wifi.networkCreate(NULL, (__bridge CFDictionaryRef)@{@"SSID_STR": @"Quay", @"CAPABILITIES": @0x11});
    printf("made %s password %d\n", [(__bridge NSString *)wifi.ssid(network) UTF8String], wifi.requiresPassword(network));
    printf("password at first %s\n", wifi.copyPassword(network) ? "set" : "none");
    wifi.setPassword(network, CFSTR("made up"));
    NSString *password = CFBridgingRelease(wifi.copyPassword(network));
    printf("then %s\n", password.UTF8String);
    wifi.removePassword(network);
    printf("removed %d\n", wifi.copyPassword(network) == NULL);
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:1000];
    printf("joined %d", wifi.date(network, 0) != NULL);
    wifi.setDate(network, 0, (__bridge CFDateRef)date);
    printf(" %d %d\n", [date isEqual:(__bridge id)wifi.date(network, 0)], wifi.date(network, 1) != NULL);
    CFRelease(network);
    Ref open = wifi.networkCreate(NULL, (__bridge CFDictionaryRef)@{@"SSID_STR": @"Pier", @"CAPABILITIES": @1});
    printf("made %s password %d\n", [(__bridge NSString *)wifi.ssid(open) UTF8String], wifi.requiresPassword(open));
    CFRelease(open);
}

int main(void) {
    @autoreleasepool {
        if (!load()) return 1;
        Ref manager = wifi.managerCreate(NULL, 0);
        wifi.schedule(manager, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
        // The manager owns its devices: one outlives the array it came in.
        CFArrayRef devices = wifi.copyDevices(manager);
        CFIndex count = CFArrayGetCount(devices);
        printf("devices %ld\n", (long)count);
        Ref device = count ? CFArrayGetValueAtIndex(devices, 0) : NULL;
        CFRelease(devices);
        networks();
        if (!device) return 0;
        printf("%s power %d\n", [(__bridge NSString *)wifi.interfaceName(device) UTF8String], wifi.power(device));
        Ref current = wifi.currentNetwork(device);
        show(current);
        scan(device, @{@"SCAN_MERGE": @NO}, NO);
        scan(device, @{@"SCAN_MERGE": @YES}, NO);
        scan(device, @{@"SCAN_MERGE": @NO, @"SCAN_PHY_MODE": @0x1c}, NO);
        scan(device, @{@"SCAN_MERGE": @NO, @"SSID_STR": @"Office"}, NO);
        scan(device, nil, YES);
        printf("joining refused %d\n", wifi.associate(device, current, NULL, NULL) != 0);
        printf("power changed %d, then %d\n", wifi.setPower(manager, NO), wifi.power(device));
        printf("saved networks %lu\n", [CFBridgingRelease(wifi.copyNetworks(manager)) count]);
        CFRelease(current);
        wifi.unschedule(manager, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
        CFRelease(manager);
    }
    return 0;
}
