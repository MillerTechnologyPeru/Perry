#import <Foundation/Foundation.h>
#import <PushKit/PushKit.h>
#import <objc/runtime.h>
#include <assert.h>
#include <stdio.h>

@interface Recipient : NSObject <PKPushRegistryDelegate>
@end
@implementation Recipient
- (void)pushRegistry:(PKPushRegistry *)registry didUpdatePushCredentials:(PKPushCredentials *)credentials forType:(PKPushType)type {
    assert(!"No token is available");
}
@end

int main(void) {
    @autoreleasepool {
        PKPushRegistry *registry = [[PKPushRegistry alloc] initWithQueue:nil];
        assert(registry && !registry.delegate && !registry.desiredPushTypes);
        NSMutableSet *types = [NSMutableSet setWithObject:PKPushTypeFileProvider];
        registry.desiredPushTypes = types;
        [types removeAllObjects];
        assert([registry.desiredPushTypes containsObject:PKPushTypeFileProvider]);
        assert(![registry pushTokenForType:PKPushTypeFileProvider]);
        @autoreleasepool {
            Recipient *recipient = [Recipient new];
            registry.delegate = recipient;
            assert(registry.delegate == recipient);
        }
        // A weak getter may produce an autoreleased reference. Drain that
        // reference before asserting the delegate no longer exists.
        assert(!registry.delegate);
        assert([PKPushCredentials new].token.length == 0);
        assert([PKPushPayload new].dictionaryPayload.count == 0);
        Protocol *protocol = objc_getProtocol("PKPushRegistryDelegate");
        Protocol *root = objc_getProtocol("NSObject");
        assert(protocol && root && protocol_conformsToProtocol(protocol, root));
        assert(protocol_isEqual(root, @protocol(NSObject)));
        assert(class_conformsToProtocol(NSObject.class, root));
        assert(protocol_getMethodDescription(root, @selector(isEqual:), YES, YES).name);
        assert(protocol_getMethodDescription(root, @selector(debugDescription), NO, YES).name);
        assert(protocol_getMethodDescription(protocol, @selector(pushRegistry:didUpdatePushCredentials:forType:), YES, YES).name);
        assert(protocol_getMethodDescription(protocol, @selector(pushRegistry:didReceiveIncomingPushWithPayload:forType:withCompletionHandler:), NO, YES).name);
        assert(protocol_getMethodDescription(protocol, @selector(pushRegistry:didInvalidatePushTokenForType:), NO, YES).name);
        if (@available(iOS 26.4, macOS 26.4, *)) {
            assert(![PKVoIPPushMetadata new].mustReport);
            assert(protocol_getMethodDescription(protocol, @selector(pushRegistry:didReceiveIncomingVoIPPushWithPayload:metadata:withCompletionHandler:), NO, YES).name);
        }
        puts("PushKit OK");
    }
    return 0;
}
