// libPerrycrypto: the provider for /usr/lib/libcrypto.0.9.7.dylib, over
// Linux's libcrypto: the MD5 and SHA-1 digests, and what BitTorrent clients
// such as Transmission take from it (big numbers, Diffie-Hellman, RC4, base64
// BIOs, random bytes and error strings). OpenSSL 0.9.7's EVP context is a
// structure the program holds (digest, engine, flags, state), where Linux's
// is opaque, so the functions keep a context of Linux's in it. Its DH is a
// structure programs set fields of too, so that is kept the same way. Big
// numbers and BIOs were opaque already, as were RC4's and SHA-1's
// caller-held contexts, whose layouts haven't changed. The rest of the
// library stays unresolved.

// The functions 0.9.7 programs call are the ones OpenSSL 3 deprecates.
#define OPENSSL_SUPPRESS_DEPRECATED

#include "PerryCrypto.h"

#include <openssl/bio.h>
#include <openssl/bn.h>
#include <openssl/dh.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/rand.h>
#include <openssl/rc4.h>
#include <openssl/sha.h>
#include <stdlib.h>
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

// MARK: - Diffie-Hellman

/// 0.9.7's struct dh_st, up to the fields programs set and read, with room
/// for the rest of it (which they don't touch) and Linux's DH last.
typedef struct darwin_dh {
    int pad, version;
    BIGNUM *p, *g;
    long length;
    BIGNUM *pub_key, *priv_key;
    int flags;
    char *method_mont_p;
    BIGNUM *q, *j;
    unsigned char *seed;
    int seedlen;
    BIGNUM *counter;
    int references;
    void *ex_data[2];
    const void *meth;
    void *engine;
} darwin_dh;

static darwin_dh *dh_new(void) {
    darwin_dh *dh = calloc(1, sizeof(*dh));
    if (dh) {
        dh->version = 0;
        dh->references = 1;
    }
    return dh;
}

static void dh_free(darwin_dh *dh) {
    if (!dh || --dh->references > 0) return;
    BN_clear_free(dh->priv_key);
    BN_free(dh->pub_key);
    BN_free(dh->p);
    BN_free(dh->g);
    BN_free(dh->q);
    BN_free(dh->j);
    BN_free(dh->counter);
    free(dh->seed);
    free(dh);
}

/// Linux's DH with the program's parameters and keys (copies of them): the
/// private key if it has one, and the public key with it.
static DH *dh_linux(const darwin_dh *dh) {
    if (!dh || !dh->p || !dh->g) return NULL;
    DH *made = DH_new();
    BIGNUM *p = BN_dup(dh->p), *g = BN_dup(dh->g);
    if (!made || !p || !g || !DH_set0_pqg(made, p, NULL, g)) {
        BN_free(p);
        BN_free(g);
        DH_free(made);
        return NULL;
    }
    if (dh->priv_key) {
        BIGNUM *private = BN_dup(dh->priv_key), *public = dh->pub_key ? BN_dup(dh->pub_key) : NULL;
        if (!private || !DH_set0_key(made, public, private)) {
            BN_clear_free(private);
            BN_free(public);
            DH_free(made);
            return NULL;
        }
    }
    if (dh->length) DH_set_length(made, dh->length);
    return made;
}

/// Makes a public key from the private one (a new random one if there is
/// none), into the program's structure.
static int dh_generate_key(darwin_dh *dh) {
    DH *made = dh_linux(dh);
    if (!made || !DH_generate_key(made)) {
        DH_free(made);
        return 0;
    }
    const BIGNUM *public = NULL, *private = NULL;
    DH_get0_key(made, &public, &private);
    BIGNUM *public_copy = BN_dup(public), *private_copy = dh->priv_key ? NULL : BN_dup(private);
    DH_free(made);
    if (!public_copy || (!dh->priv_key && !private_copy)) {
        BN_free(public_copy);
        BN_clear_free(private_copy);
        return 0;
    }
    BN_free(dh->pub_key);
    dh->pub_key = public_copy;
    if (private_copy) dh->priv_key = private_copy;
    return 1;
}

/// The shared secret with the peer's public key, into `key`: its length, or
/// -1.
static int dh_compute_key(unsigned char *key, const BIGNUM *peer, darwin_dh *dh) {
    DH *made = dh_linux(dh);
    int length = made && dh->priv_key ? DH_compute_key(key, peer, made) : -1;
    DH_free(made);
    return length;
}

// MARK: - The rest

/// 0.9.7's pseudo-random bytes, which needn't be unpredictable: 1 for bytes
/// that are, which these always are.
static int rand_pseudo_bytes(unsigned char *buffer, int count) {
    return RAND_bytes(buffer, count) == 1 ? 1 : -1;
}

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    static const struct { const char *name; void *function; } functions[] = {
        {"_EVP_md5", (void *)EVP_md5},
        {"_EVP_DigestInit", (void *)digest_init},
        {"_EVP_DigestUpdate", (void *)digest_update},
        {"_EVP_DigestFinal", (void *)digest_final},
        // The low-level SHA context still uses the same caller-owned layout.
        {"_SHA1_Init", (void *)SHA1_Init},
        {"_SHA1_Update", (void *)SHA1_Update},
        {"_SHA1_Final", (void *)SHA1_Final},
        {"_DH_new", (void *)dh_new},
        {"_DH_free", (void *)dh_free},
        {"_DH_generate_key", (void *)dh_generate_key},
        {"_DH_compute_key", (void *)dh_compute_key},
        {"_RAND_pseudo_bytes", (void *)rand_pseudo_bytes},
        {"_RAND_bytes", (void *)RAND_bytes},
        // Big numbers and BIOs are handles, as Linux's are; BIO_ctrl's
        // commands have kept their numbers, and BUF_MEM keeps its data
        // pointer where 0.9.7's had it.
        {"_BN_new", (void *)BN_new},
        {"_BN_free", (void *)BN_free},
        {"_BN_clear_free", (void *)BN_clear_free},
        {"_BN_bin2bn", (void *)BN_bin2bn},
        {"_BN_bn2bin", (void *)BN_bn2bin},
        {"_BN_num_bits", (void *)BN_num_bits},
        {"_BN_rand", (void *)BN_rand},
        {"_BIO_new", (void *)BIO_new},
        {"_BIO_free", (void *)BIO_free},
        {"_BIO_free_all", (void *)BIO_free_all},
        {"_BIO_push", (void *)BIO_push},
        {"_BIO_read", (void *)BIO_read},
        {"_BIO_write", (void *)BIO_write},
        {"_BIO_ctrl", (void *)BIO_ctrl},
        {"_BIO_s_mem", (void *)BIO_s_mem},
        {"_BIO_f_base64", (void *)BIO_f_base64},
        {"_BIO_new_mem_buf", (void *)BIO_new_mem_buf},
        // RC4_KEY is still two counters and 256 of them, the caller's.
        {"_RC4_set_key", (void *)RC4_set_key},
        {"_RC4", (void *)RC4},
        {"_ERR_get_error", (void *)ERR_get_error},
        {"_ERR_error_string_n", (void *)ERR_error_string_n},
    };
    for (size_t i = 0; i < sizeof(functions) / sizeof(*functions); i++)
        if (strcmp(name, functions[i].name) == 0) return functions[i].function;
    return NULL;
}
