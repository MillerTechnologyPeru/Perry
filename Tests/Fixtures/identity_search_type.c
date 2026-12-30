// Intel macOS. Register legacy identity searches without opening a keychain.
#include <Security/Security.h>

int main(void) {
    CFTypeID search = SecIdentitySearchGetTypeID();
    if (!search || search != SecIdentitySearchGetTypeID()) return 1;
    if (search == SecIdentityGetTypeID() || search == SecKeychainSearchGetTypeID()) return 2;
    return 0;
}
