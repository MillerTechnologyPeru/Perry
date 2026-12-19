// Sonar: what CoreWLAN and MobileWiFi report about the Wi-Fi the device is on
// and the networks it hears, for checking a provider on real hardware (an
// Android phone's WifiManager). What it prints depends on the place, so there
// is no reference.

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/message.h>

#pragma clang diagnostic ignored "-Warc-performSelector-leaks"

typedef const void *Ref;
typedef void (*Scanned)(Ref device, CFArrayRef networks, int error, void *context);

static NSString *text(id object, NSString *key) {
    @try { return [[object valueForKey:key] description] ?: @"nil"; } @catch (id e) { return @"unsupported"; }
}

static void coreWLAN(void) {
    dlopen("/System/Library/Frameworks/CoreWLAN.framework/CoreWLAN", RTLD_NOW);
    id client = [NSClassFromString(@"CWWiFiClient") performSelector:NSSelectorFromString(@"sharedWiFiClient")];
    id interface = [client performSelector:NSSelectorFromString(@"interface")];
    printf("CoreWLAN interface %s\n", text(interface, @"interfaceName").UTF8String);
    if (!interface) return;
    for (NSString *key in @[@"hardwareAddress", @"powerOn", @"ssid", @"bssid", @"rssiValue", @"noiseMeasurement"])
        printf("  %s: %s\n", key.UTF8String, text(interface, key).UTF8String);
    id channel = [interface valueForKey:@"wlanChannel"];
    printf("  channel: %s band %s\n", text(channel, @"channelNumber").UTF8String, text(channel, @"channelBand").UTF8String);
    NSError *error = nil;
    NSSet *found = ((id (*)(id, SEL, id, NSError **))objc_msgSend)(interface, NSSelectorFromString(@"scanForNetworksWithSSID:error:"), nil, &error);
    printf("CoreWLAN scan: %lu networks\n", (unsigned long)found.count);
    for (id network in found)
        printf("  %s %s RSSI %s channel %s security %s\n", text(network, @"ssid").UTF8String, text(network, @"bssid").UTF8String,
               text(network, @"rssiValue").UTF8String, text([network valueForKey:@"wlanChannel"], @"channelNumber").UTF8String,
               text(network, @"securityMode").UTF8String);
}

static struct {
    Ref (*managerCreate)(CFAllocatorRef, int);
    void (*schedule)(Ref, CFRunLoopRef, CFStringRef);
    CFArrayRef (*copyDevices)(Ref);
    CFStringRef (*interfaceName)(Ref);
    Boolean (*power)(Ref);
    Ref (*currentNetwork)(Ref);
    int (*scan)(Ref, CFDictionaryRef, Scanned, void *);
    CFDictionaryRef (*copyRecord)(Ref);
    CFStringRef (*ssid)(Ref);
} wifi;

static void show(Ref network) {
    if (!network) { printf("  none\n"); return; }
    NSDictionary *record = CFBridgingRelease(wifi.copyRecord(network));
    printf("  %s %s channel %s RSSI %s\n", [(__bridge NSString *)wifi.ssid(network) UTF8String], [record[@"BSSID"] UTF8String],
           [record[@"CHANNEL"] description].UTF8String, [record[@"RSSI"] description].UTF8String);
}

static void scanned(Ref device, CFArrayRef networks, int error, void *context) {
    printf("MobileWiFi scan: error %d, %ld networks\n", error, networks ? (long)CFArrayGetCount(networks) : -1);
    for (id network in (__bridge NSArray *)networks) show((__bridge Ref)network);
    dispatch_semaphore_signal((__bridge dispatch_semaphore_t)context);
}

static void mobileWiFi(void) {
    void *library = dlopen("/System/Library/PrivateFrameworks/MobileWiFi.framework/MobileWiFi", RTLD_NOW);
    const char *names[] = {"WiFiManagerClientCreate", "WiFiManagerClientScheduleWithRunLoop", "WiFiManagerClientCopyDevices", "WiFiDeviceClientGetInterfaceName", "WiFiDeviceClientGetPower",
                           "WiFiDeviceClientCopyCurrentNetwork", "WiFiDeviceClientScanAsync", "WiFiNetworkCopyRecord", "WiFiNetworkGetSSID"};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++)
        if (!(((void **)&wifi)[i] = library ? dlsym(library, names[i]) : NULL)) { printf("no %s\n", names[i]); return; }
    Ref manager = wifi.managerCreate(NULL, 0);
    wifi.schedule(manager, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
    CFArrayRef devices = wifi.copyDevices(manager);
    printf("MobileWiFi devices %ld\n", devices ? (long)CFArrayGetCount(devices) : -1);
    if (!devices || !CFArrayGetCount(devices)) return;
    Ref device = CFArrayGetValueAtIndex(devices, 0);
    printf("  %s power %d\n", [(__bridge NSString *)wifi.interfaceName(device) UTF8String], wifi.power(device));
    show(wifi.currentNetwork(device));
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [NSThread detachNewThreadWithBlock:^{
        int started = wifi.scan(device, NULL, scanned, (__bridge void *)done);
        if (started) { printf("scan refused %d\n", started); dispatch_semaphore_signal(done); }
    }];
    // The scan's callback arrives on the run loop the manager is scheduled on.
    for (int i = 0; i < 300 && dispatch_semaphore_wait(done, DISPATCH_TIME_NOW); i++)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

int main(void) {
    @autoreleasepool {
        coreWLAN();
        mobileWiFi();
    }
    return 0;
}
