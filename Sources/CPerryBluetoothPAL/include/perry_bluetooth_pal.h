#ifndef PERRY_BLUETOOTH_PAL_H
#define PERRY_BLUETOOTH_PAL_H

// The platform abstraction layer under Perry's CoreBluetooth: what a platform provides so a Darwin
// app's CBCentralManager works on it. A PAL is a shared library of its own (libPerryBluetooth<Name>.so:
// BlueZ on Linux and ChromeOS, android.bluetooth on Android) that exports perry_bluetooth_pal and is
// found and opened at run time, so a platform's Bluetooth needs no change to the provider and the
// provider needs no platform's libraries. The interface is C, not Swift protocols: a C ABI is stable
// across compilers, Swift runtimes (Android's libraries each carry their own static copy, whose
// protocol and type metadata do not meet) and languages, as a ChromeOS PAL in C++ over Chrome's
// Bluetooth may be.
//
// The provider calls the PAL's operations from any thread; the PAL calls the provider's callbacks (the
// perry_bt_host it was created with) from any thread, in order, never from inside an operation. A
// request id the provider makes up names an operation, and the PAL answers each with one `completed`.
// Strings are UTF-8 and, like arrays and bytes, valid for the length of the call they are passed in:
// the receiver copies. Addresses are "AA:BB:CC:DD:EE:FF"; UUIDs lower-case, hyphenated, 128-bit.
// Attributes are numbered by their order in the device's database: services from 0, a service's
// characteristics from 0, a characteristic's descriptors from 0.

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PERRY_BLUETOOTH_PAL_ABI 1

/// An attribute index that is not there: a read of a characteristic has no descriptor.
#define PERRY_BT_NONE (-1)

typedef struct {
    const uint8_t *bytes;
    size_t length;
} perry_bt_bytes;

typedef struct {
    const char *uuid;
    perry_bt_bytes data;
} perry_bt_service_data;

/// What a scan heard of a device, one advertisement.
typedef struct {
    const char *address;
    /// The advertised or cached name; NULL without one.
    const char *name;
    int rssi;
    bool connectable;
    bool has_tx_power;
    int tx_power;
    const char *const *service_uuids;
    size_t service_uuid_count;
    bool has_manufacturer;
    uint16_t manufacturer_id;
    perry_bt_bytes manufacturer_data;
    const perry_bt_service_data *service_data;
    size_t service_data_count;
} perry_bt_advertisement;

typedef enum { PERRY_BT_SERVICE = 0, PERRY_BT_CHARACTERISTIC = 1, PERRY_BT_DESCRIPTOR = 2 } perry_bt_attribute_kind;

/// One attribute of a device's database. A characteristic's `properties` are GATT's bits (broadcast 0x01,
/// read 0x02, write without response 0x04, write 0x08, notify 0x10, indicate 0x20, signed writes 0x40,
/// extended 0x80).
typedef struct {
    perry_bt_attribute_kind kind;
    int service;
    int characteristic;
    int descriptor;
    const char *uuid;
    unsigned properties;
    bool primary;
} perry_bt_attribute;

/// The provider's side: what the PAL reports. `context` is passed back with each call.
typedef struct {
    void *context;
    /// The adapter: whether the platform has Bluetooth LE, whether it is on, and whether the app may use it.
    /// Called when it starts, and each time one changes.
    void (*adapter_changed)(void *context, bool supported, bool powered, bool authorized);
    void (*advertisement)(void *context, const perry_bt_advertisement *advertisement);
    /// The link is up (not yet its database).
    void (*connected)(void *context, const char *address);
    /// The link is down, or never came up: `status` is the platform's (0: asked for), `was_connected` whether
    /// the link had come up.
    void (*disconnected)(void *context, const char *address, int status, bool was_connected);
    void (*mtu)(void *context, const char *address, int mtu);
    /// The device's database, resolved: after `connected`, all at once.
    void (*database)(void *context, const char *address, const perry_bt_attribute *attributes, size_t count);
    /// A characteristic notified or indicated.
    void (*notification)(void *context, const char *address, int service, int characteristic, perry_bt_bytes value);
    /// An operation is done: ATT's status (0 success; 2 read, 3 write not permitted; 5, 15 authentication,
    /// encryption; 6 not supported; 7 offset; 13 length), or 133 for what failed otherwise; and the bytes read.
    void (*completed)(void *context, uint64_t request, int status, perry_bt_bytes value);
} perry_bt_host;

/// The PAL's side. Each operation but create returns false when it cannot be started, and then no
/// `completed` follows.
typedef struct {
    /// PERRY_BLUETOOTH_PAL_ABI the PAL was built against; the provider refuses another.
    uint32_t abi;
    /// A new instance; reports the adapter's state at once and when it changes. NULL on failure.
    void *(*create)(const perry_bt_host *host);
    void (*destroy)(void *instance);
    /// Asks the user for what the app needs (Android's runtime permissions); the answer is an adapter change.
    void (*authorize)(void *instance);
    bool (*scan_start)(void *instance, const char *const *service_uuids, size_t count, bool duplicates);
    void (*scan_stop)(void *instance);
    /// Answered by `connected` or `disconnected`.
    bool (*connect)(void *instance, const char *address);
    bool (*disconnect)(void *instance, const char *address);
    bool (*read)(void *instance, const char *address, int service, int characteristic, int descriptor, uint64_t request);
    /// A characteristic (descriptor is PERRY_BT_NONE) or descriptor; `with_response` for a characteristic's.
    bool (*write)(void *instance, const char *address, int service, int characteristic, int descriptor,
                  bool with_response, perry_bt_bytes value, uint64_t request);
    bool (*set_notify)(void *instance, const char *address, int service, int characteristic, bool enabled, uint64_t request);
    /// Completed with the RSSI as one signed byte.
    bool (*read_rssi)(void *instance, const char *address, uint64_t request);
} perry_bt_pal_ops;

/// What a PAL library exports, by this name.
typedef const perry_bt_pal_ops *(*perry_bluetooth_pal_function)(void);
const perry_bt_pal_ops *perry_bluetooth_pal(void);

#ifdef __cplusplus
}
#endif
#endif
