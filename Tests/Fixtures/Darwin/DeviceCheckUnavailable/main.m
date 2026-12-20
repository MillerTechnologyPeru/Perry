#import <Foundation/Foundation.h>
#import <DeviceCheck/DeviceCheck.h>
#import <assert.h>
#import <stdio.h>

static void verifyFailure(id result, NSError *error) {
    assert(result == nil);
    assert([error.domain isEqualToString:DCErrorDomain]);
    assert(error.code == DCErrorFeatureUnsupported);
}

int main(void) {
    @autoreleasepool {
        __block unsigned int calls = 0;
        DCDevice *device = DCDevice.currentDevice;
        assert(device && device == DCDevice.currentDevice);
        assert(!device.supported);
        [device generateTokenWithCompletionHandler:^(NSData *token, NSError *error) {
            verifyFailure(token, error);
            calls++;
        }];
        DCAppAttestService *service = DCAppAttestService.sharedService;
        assert(service && service == DCAppAttestService.sharedService);
        assert(!service.supported);
        [service generateKeyWithCompletionHandler:^(NSString *key, NSError *error) {
            verifyFailure(key, error);
            calls++;
        }];
        [service attestKey:@"test" clientDataHash:[NSData data] completionHandler:^(NSData *data, NSError *error) {
            verifyFailure(data, error);
            calls++;
        }];
        [service generateAssertion:@"test" clientDataHash:[NSData data] completionHandler:^(NSData *data, NSError *error) {
            verifyFailure(data, error);
            calls++;
        }];
        assert(calls == 4);
        puts("DeviceCheck OK");
    }
    return 0;
}
