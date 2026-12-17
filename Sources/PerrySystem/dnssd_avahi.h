#ifndef PERRY_DNSSD_AVAHI_H
#define PERRY_DNSSD_AVAHI_H

#include <stddef.h>
#include <stdint.h>

// Avahi's optional runtime ABI. Perry can build and run without the Avahi SDK.
typedef struct AvahiClient AvahiClient;
typedef struct AvahiPoll AvahiPoll;
typedef struct AvahiThreadedPoll AvahiThreadedPoll;
typedef struct AvahiServiceBrowser AvahiServiceBrowser;
typedef struct AvahiRecordBrowser AvahiRecordBrowser;

enum {
    AVAHI_UNSPEC = -1,
    AVAHI_LOOKUP_USE_MULTICAST = 2,
    AVAHI_BROWSER_NEW = 0,
    AVAHI_BROWSER_REMOVE = 1,
    AVAHI_BROWSER_FAILURE = 4,
};

typedef void (*AvahiClientCallback)(AvahiClient *, int, void *);
typedef void (*AvahiServiceBrowserCallback)(AvahiServiceBrowser *, int, int, int,
                                             const char *, const char *, const char *, int, void *);
typedef void (*AvahiRecordBrowserCallback)(AvahiRecordBrowser *, int, int, int,
                                            const char *, uint16_t, uint16_t, const void *, size_t, int, void *);

#endif
