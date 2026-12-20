#import <Foundation/Foundation.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <assert.h>

int main(void) {
    @autoreleasepool {
        CBUUID *shortUUID = [CBUUID UUIDWithString:@"180d"];
        CBUUID *expanded = [CBUUID UUIDWithString:@"0000180D-0000-1000-8000-00805F9B34FB"];
        CBUUID *wide = [CBUUID UUIDWithString:@"12345678"];
        CBUUID *full = [CBUUID UUIDWithString:@"00112233-4455-6677-8899-AABBCCDDEEFF"];
        assert([shortUUID.UUIDString isEqualToString:@"180D"] && shortUUID.data.length == 2);
        assert([shortUUID isEqual:expanded] && [expanded.UUIDString isEqualToString:@"0000180D-0000-1000-8000-00805F9B34FB"] && expanded.data.length == 16 && expanded.hash == shortUUID.hash);
        assert([wide.UUIDString isEqualToString:@"12345678"] && wide.data.length == 4);
        assert([full.UUIDString isEqualToString:@"00112233-4455-6677-8899-AABBCCDDEEFF"] && full.data.length == 16);
        assert([[CBUUID UUIDWithData:full.data] isEqual:full]);
        assert([[CBUUID UUIDWithNSUUID:[[NSUUID alloc] initWithUUIDString:full.UUIDString]] isEqual:full]);
        puts("Bluetooth UUID ABI OK");
    }
}
