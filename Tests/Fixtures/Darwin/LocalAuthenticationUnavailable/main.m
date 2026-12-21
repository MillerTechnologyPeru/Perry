#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <assert.h>
#import <stdio.h>

int main(void) {
    @autoreleasepool {
        __block unsigned int calls = 0;
        LAContext *context = [[LAContext alloc] init];
        NSError *error = nil;
        assert(![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&error]);
        assert([error.domain isEqualToString:LAErrorDomain]);
        assert(error.code == LAErrorPasscodeNotSet);
        assert(![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&error]);
        assert(error.code == LAErrorBiometryNotAvailable);
        [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"test" reply:^(BOOL success, NSError *failure) {
            assert(!success);
            assert(failure.code == LAErrorPasscodeNotSet);
            calls++;
        }];
        assert(context.biometryType == LABiometryTypeNone);
        context.localizedReason = @"reason";
        assert([context.localizedReason isEqualToString:@"reason"]);
        assert([context setCredential:[NSData data] type:LACredentialTypeApplicationPassword]);
        assert([context isCredentialSet:LACredentialTypeApplicationPassword]);
        assert(LATouchIDAuthenticationMaximumAllowableReuseDuration == 300);

        LARight *right = [[LARight alloc] initWithRequirement:LAAuthenticationRequirement.biometryRequirement];
        assert(right.state == LARightStateUnknown);
        [right authorizeWithLocalizedReason:@"test" completion:^(NSError *failure) {
            assert(failure.code == LAErrorPasscodeNotSet);
            calls++;
        }];
        assert(right.state == LARightStateNotAuthorized);

        [LARightStore.sharedStore saveRight:right identifier:@"id" completion:^(LAPersistedRight *saved, NSError *failure) {
            assert(saved && !failure);
            calls++;
        }];
        [LARightStore.sharedStore removeRightForIdentifier:@"id" completion:^(NSError *failure) {
            assert(!failure);
            calls++;
        }];

        LAEnvironmentState *state = LAEnvironment.currentUser.state;
        assert(!state.biometry);
        assert(state.userPassword && !state.userPassword.isSet);
        assert(calls == 4);
        puts("LocalAuthentication OK");
    }
    return 0;
}
