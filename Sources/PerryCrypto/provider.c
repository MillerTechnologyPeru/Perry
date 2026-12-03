// libPerrycrypto: the provider for /usr/lib/libcrypto.0.9.7.dylib, for the
// MD5 digests programs take with it. OpenSSL 0.9.7's digest context is a
// structure the program holds (digest, engine, flags, state), where Linux's
// is opaque, so the functions keep a context of Linux's in it. The rest of
// the library stays unresolved.

#include "PerryCrypto.h"

#include <openssl/evp.h>
#include <string.h>

typedef struct darwin_md_ctx {
    const EVP_MD *digest;
    void *engine;
    unsigned long flags;
    EVP_MD_CTX *state;
} darwin_md_ctx;

/// The context is not initialized yet, so nothing in it is freed.
static int digest_init(darwin_md_ctx *context, const EVP_MD *digest) {
    memset(context, 0, sizeof(*context));
    context->digest = digest;
    context->state = EVP_MD_CTX_new();
    return context->state && EVP_DigestInit_ex(context->state, digest, NULL);
}

static int digest_update(darwin_md_ctx *context, const void *data, size_t count) {
    return context->state && EVP_DigestUpdate(context->state, data, count);
}

/// 0.9.7's also cleans up the context.
static int digest_final(darwin_md_ctx *context, unsigned char *digest, unsigned int *size) {
    int done = context->state && EVP_DigestFinal_ex(context->state, digest, size);
    EVP_MD_CTX_free(context->state);
    context->state = NULL;
    return done;
}

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    static const struct { const char *name; void *function; } functions[] = {
        {"_EVP_md5", (void *)EVP_md5},
        {"_EVP_DigestInit", (void *)digest_init},
        {"_EVP_DigestUpdate", (void *)digest_update},
        {"_EVP_DigestFinal", (void *)digest_final},
    };
    for (size_t i = 0; i < sizeof(functions) / sizeof(*functions); i++)
        if (strcmp(name, functions[i].name) == 0) return functions[i].function;
    return NULL;
}
