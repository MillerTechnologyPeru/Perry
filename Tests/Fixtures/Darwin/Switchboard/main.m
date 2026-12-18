// The dynamic store as a program reads the machine's network from it, sockets
// kept to one interface, and NSHost. The iOS SDK leaves the store and NSHost
// out, though iOS has them, so they are looked up. What a machine's network is
// differs, so this prints whether the store's entries agree with each other.

#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <stdio.h>
#include <sys/socket.h>
#include <unistd.h>

static void *library;

static NSString *constant(const char *name) {
    void *const *value = dlsym(library, name);
    return value ? (__bridge NSString *)*value : @"missing";
}

static CFArrayRef (*copyKeyList)(void *, CFStringRef);
static CFPropertyListRef (*copyValue)(void *, CFStringRef);
static CFDictionaryRef (*copyMultiple)(void *, CFArrayRef, CFArrayRef);
static int (*lastError)(void);
static void *store;

static NSArray *keys(NSString *pattern) {
    return CFBridgingRelease(copyKeyList(store, (__bridge CFStringRef)pattern));
}

static id value(NSString *key) {
    return CFBridgingRelease(copyValue(store, (__bridge CFStringRef)key));
}

static void checkConstants(void) {
    const char *names[] = {
        "kSCCompNetwork", "kSCCompService", "kSCCompGlobal", "kSCCompInterface", "kSCCompSystem", "kSCCompAnyRegex",
        "kSCPropNetIPv4Addresses", "kSCPropNetIPv4BroadcastAddresses", "kSCPropNetIPv4ConfigMethod", "kSCPropNetIPv4Router",
        "kSCPropNetIPv4SubnetMasks", "kSCPropNetIPv6Addresses", "kSCPropNetIPv6ConfigMethod", "kSCPropNetIPv6Flags",
        "kSCPropNetIPv6PrefixLength", "kSCPropNetIPv6Router", "kSCPropNetDNSDomainName", "kSCPropNetDNSSearchDomains",
        "kSCPropNetDNSServerAddresses", "kSCPropNetLinkActive", "kSCPropInterfaceName", "kSCPropUserDefinedName",
        "kSCPropNetInterfaceDeviceName", "kSCPropNetInterfaceHardware", "kSCPropNetInterfaceType",
        "kSCValNetInterfaceTypeEthernet", "kSCValNetIPv4ConfigMethodDHCP", "kSCValNetIPv6ConfigMethodAutomatic",
    };
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) printf("%s %s\n", names[i], constant(names[i]).UTF8String);
}

static void checkPatterns(void) {
    NSArray *patterns = @[
        @"State:/Network/Interface", @"^State:/Network/Interface$", @"Network/Interface", @"State:/Network/Interf",
        @"State:/Network/(Interface|Nowhere)", @"State:/Nowhere", @"[",
    ];
    for (NSString *pattern in patterns) {
        NSArray *found = keys(pattern);
        printf("pattern %s: %s\n", pattern.UTF8String, found ? [[found componentsJoinedByString:@" "] UTF8String] : "NULL");
        if (!found) printf("error %d\n", lastError());
    }
    id missing = value(@"State:/Nowhere");
    printf("missing key: %d, error %d\n", missing == nil, lastError());
    NSDictionary *multiple = CFBridgingRelease(copyMultiple(store, (__bridge CFArrayRef)@[@"State:/Nowhere", @"Setup:/Network/HostNames"],
                                                            (__bridge CFArrayRef)@[@"State:/Network/Interfac."]));
    printf("multiple: %s\n", [[multiple.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String);
}

// Every address the store gives an interface is one getifaddrs does.
static BOOL hasAddress(NSString *interface, NSString *address, int family) {
    struct ifaddrs *list;
    BOOL found = NO;
    if (getifaddrs(&list) != 0) return NO;
    for (struct ifaddrs *entry = list; entry && !found; entry = entry->ifa_next) {
        if (!entry->ifa_addr || entry->ifa_addr->sa_family != family || strcmp(entry->ifa_name, interface.UTF8String) != 0) continue;
        char text[INET6_ADDRSTRLEN];
        const void *bytes = family == AF_INET ? (void *)&((struct sockaddr_in *)entry->ifa_addr)->sin_addr
                                              : (void *)&((struct sockaddr_in6 *)entry->ifa_addr)->sin6_addr;
        struct in6_addr plain;
        if (family == AF_INET6) {
            // The kernel keeps a link-local address's scope inside it.
            memcpy(&plain, bytes, sizeof(plain));
            if (IN6_IS_ADDR_LINKLOCAL(&plain)) plain.s6_addr[2] = plain.s6_addr[3] = 0;
            bytes = &plain;
        }
        inet_ntop(family, bytes, text, sizeof(text));
        found = strcmp(text, address.UTF8String) == 0;
    }
    freeifaddrs(list);
    return found;
}

static void checkNetwork(void) {
    NSArray *interfaces = value(@"State:/Network/Interface")[@"Interfaces"];
    BOOL loopback = NO, named = YES, addresses = YES, prefixes = YES;
    NSString *mask = nil;
    for (NSString *name in interfaces) {
        named &= if_nametoindex(name.UTF8String) != 0;
        NSDictionary *ipv4 = value([NSString stringWithFormat:@"State:/Network/Interface/%@/IPv4", name]);
        for (NSString *address in ipv4[@"Addresses"]) {
            addresses &= hasAddress(name, address, AF_INET);
            if (![address isEqualToString:@"127.0.0.1"]) continue;
            loopback = YES;
            mask = [ipv4[@"SubnetMasks"] firstObject];
        }
        NSDictionary *ipv6 = value([NSString stringWithFormat:@"State:/Network/Interface/%@/IPv6", name]);
        for (NSString *address in ipv6[@"Addresses"]) addresses &= hasAddress(name, address, AF_INET6);
        prefixes &= [ipv6[@"Addresses"] count] == [ipv6[@"PrefixLength"] count];
    }
    printf("interfaces: named %d, loopback %d %s, addresses %d, prefixes %d\n", named, loopback, mask.UTF8String ?: "no mask",
           addresses, prefixes);

    NSDictionary *global = value(@"State:/Network/Global/IPv4");
    NSString *service = global[@"PrimaryService"];
    NSDictionary *ipv4 = value([NSString stringWithFormat:@"State:/Network/Service/%@/IPv4", service]);
    NSString *pattern = [NSString stringWithFormat:@"Setup:/Network/Service/%@/Interface", constant("kSCCompAnyRegex")];
    NSArray *services = keys(pattern);
    BOOL devices = services.count > 0;
    for (NSString *key in services) devices &= [value(key)[@"Type"] isKindOfClass:NSString.class];
    printf("services: devices %d, primary %d, its interface %d, its router %d\n", devices, [ipv4[@"Addresses"] count] > 0,
           [ipv4[@"InterfaceName"] isEqual:global[@"PrimaryInterface"]], [ipv4[@"Router"] isEqual:global[@"Router"]]);
    NSDictionary *setup = value([NSString stringWithFormat:@"Setup:/Network/Service/%@", service]);
    printf("primary service: named %d\n", [setup[@"UserDefinedName"] length] > 0);
}

static void checkSocket(const char *name, int family, int level, int option) {
    int loopback = 0;
    struct ifaddrs *list;
    if (getifaddrs(&list) == 0) {
        for (struct ifaddrs *entry = list; entry; entry = entry->ifa_next) {
            if (entry->ifa_flags & IFF_LOOPBACK) loopback = (int)if_nametoindex(entry->ifa_name);
        }
        freeifaddrs(list);
    }
    int tcp = socket(family, SOCK_STREAM, 0), index = -1;
    socklen_t length = sizeof(index);
    int result = getsockopt(tcp, level, option, &index, &length);
    printf("%s: at first %d %d", name, result, index);
    index = 99999;
    errno = 0;
    result = setsockopt(tcp, level, option, &index, sizeof(index));
    printf(", no such interface %d %s", result, errno == ENXIO ? "ENXIO" : "other");
    errno = 0;
    result = setsockopt(tcp, level, option, &loopback, 1);
    printf(", too short %d %s", result, errno == EINVAL ? "EINVAL" : "other");
    for (int i = 0; i < 2; i++) {
        result = setsockopt(tcp, level, option, &loopback, sizeof(loopback));
        index = -1;
        getsockopt(tcp, level, option, &index, &length);
        printf(", loopback %d %d", result, index == loopback);
    }
    printf("\n");
    close(tcp);
}

static void checkConnection(void) {
    int listener = socket(AF_INET, SOCK_STREAM, 0), client = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in address = { .sin_len = sizeof(address), .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
    socklen_t length = sizeof(address);
    bind(listener, (struct sockaddr *)&address, sizeof(address));
    listen(listener, 1);
    getsockname(listener, (struct sockaddr *)&address, &length);
    int index = (int)if_nametoindex("lo0") ?: (int)if_nametoindex("lo");
    int bound = setsockopt(client, IPPROTO_IP, IP_BOUND_IF, &index, sizeof(index));
    printf("bound connection: %d %d\n", bound, connect(client, (struct sockaddr *)&address, sizeof(address)));
    close(client);
    close(listener);
}

@protocol Host
+ (id<Host>)currentHost;
+ (id<Host>)hostWithName:(NSString *)name;
+ (id<Host>)hostWithAddress:(NSString *)address;
- (NSString *)address;
- (NSArray<NSString *> *)addresses;
- (NSArray<NSString *> *)names;
@end

/// NSHost, which AirPort Utility tells by whether the Internet is there.
static void checkHosts(void) {
    Class<Host> host = NSClassFromString(@"NSHost");
    id<Host> numeric = [host hostWithAddress:@"127.0.0.1"], local = [host hostWithName:@"localhost"], missing = [host hostWithName:@"perry.invalid"];
    printf("127.0.0.1: %s\n", [numeric address].UTF8String);
    printf("localhost: named so %d, at 127.0.0.1 %d, address is among addresses %d\n", [[local names] containsObject:@"localhost"],
           [[local addresses] containsObject:@"127.0.0.1"], [[local addresses] containsObject:[local address] ?: @""]);
    printf("no such host: object %d, %lu names, %lu addresses, address %s\n", missing != nil, (unsigned long)[[missing names] count],
           (unsigned long)[[missing addresses] count], [missing address].UTF8String ?: "nil");
    printf("this one has names %d and addresses %d\n", [[[host currentHost] names] count] > 0, [[[host currentHost] addresses] count] > 0);
}

static void changed(const void *session, CFArrayRef keys, void *info) {
    printf("changed on the main thread %d, info %s\n", NSThread.isMainThread, (const char *)info);
    for (NSString *key in [(__bridge NSArray *)keys sortedArrayUsingSelector:@selector(compare:)]) printf("  %s\n", key.UTF8String);
    fflush(stdout);
}

/// How a session is told of changes: what may be asked of it.
static void checkNotifications(void) {
    typedef struct { CFIndex version; void *info; const void *(*retain)(const void *); void (*release)(const void *); void *describe; } Context;
    void *(*create)(CFAllocatorRef, CFStringRef, void *, Context *) = dlsym(library, "SCDynamicStoreCreate");
    Boolean (*setKeys)(void *, CFArrayRef, CFArrayRef) = dlsym(library, "SCDynamicStoreSetNotificationKeys");
    Boolean (*setQueue)(void *, dispatch_queue_t) = dlsym(library, "SCDynamicStoreSetDispatchQueue");
    CFArrayRef (*copyNotified)(void *) = dlsym(library, "SCDynamicStoreCopyNotifiedKeys");
    CFRunLoopSourceRef (*createSource)(CFAllocatorRef, void *, CFIndex) = dlsym(library, "SCDynamicStoreCreateRunLoopSource");
    Context context = {.info = "kept"};
    NSArray *keys = @[@"State:/Network/Global/IPv4"], *patterns = @[@"State:/Network/Interface/.*/IPv4"];

    void *sourced = create(NULL, CFSTR("Switchboard"), changed, &context);
    printf("watching nothing %d, keys %d", setKeys(sourced, NULL, NULL), setKeys(sourced, (__bridge CFArrayRef)keys, (__bridge CFArrayRef)patterns));
    printf(", a bad pattern %d, error %d\n", setKeys(sourced, NULL, (__bridge CFArrayRef)@[@"("]), lastError());
    NSArray *notified = CFBridgingRelease(copyNotified(sourced));
    printf("changed so far %lu\n", (unsigned long)notified.count);
    CFRunLoopSourceRef source = createSource(NULL, sourced, 0), again = createSource(NULL, sourced, 0);
    printf("a source %d, the same %d", source != NULL, source == again);
    printf(", a queue as well %d, error %d\n", setQueue(sourced, dispatch_get_main_queue()), lastError());

    void *queued = create(NULL, CFSTR("Switchboard"), changed, &context);
    printf("a queue %d", setQueue(queued, dispatch_get_main_queue()));
    printf(", another %d, error %d", setQueue(queued, dispatch_get_main_queue()), lastError());
    CFRunLoopSourceRef refused = createSource(NULL, queued, 0);
    printf(", a source as well %d, error %d\n", refused != NULL, lastError());
    printf("no queue %d", setQueue(queued, NULL));
    printf(", again %d, error %d\n", setQueue(queued, NULL), lastError());

    // With the argument "watch", says what changes for that many seconds,
    // first by a source and then by a queue.
    NSArray *arguments = NSProcessInfo.processInfo.arguments;
    NSUInteger at = [arguments indexOfObject:@"watch"];
    if (at != NSNotFound) {
        NSTimeInterval seconds = [arguments[at + 1] doubleValue];
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopDefaultMode);
        printf("watching by a source\n");
        fflush(stdout);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
        setKeys(sourced, NULL, NULL);
        setKeys(queued, (__bridge CFArrayRef)keys, (__bridge CFArrayRef)patterns);
        setQueue(queued, dispatch_get_main_queue());
        printf("watching by a queue\n");
        fflush(stdout);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
        setQueue(queued, NULL);
    }
    CFRelease(source);
    CFRelease(again);
    CFRelease(sourced);
    CFRelease(queued);
}

int main(void) {
    @autoreleasepool {
        library = dlopen("/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration", RTLD_NOW);
        void *(*create)(CFAllocatorRef, CFStringRef, void *, void *) = dlsym(library, "SCDynamicStoreCreate");
        copyKeyList = dlsym(library, "SCDynamicStoreCopyKeyList");
        copyValue = dlsym(library, "SCDynamicStoreCopyValue");
        copyMultiple = dlsym(library, "SCDynamicStoreCopyMultiple");
        lastError = dlsym(library, "SCError");
        store = create(NULL, CFSTR("Switchboard"), NULL, NULL);
        checkConstants();
        checkPatterns();
        checkNetwork();
        checkNotifications();
        checkSocket("IP_BOUND_IF", AF_INET, IPPROTO_IP, IP_BOUND_IF);
        checkSocket("IPV6_BOUND_IF", AF_INET6, IPPROTO_IPV6, IPV6_BOUND_IF);
        checkConnection();
        checkHosts();
    }
    return 0;
}
