// libPerryAppleSRP: the provider for /System/Library/PrivateFrameworks/
// AppleSRP.framework, Apple's copy of Stanford's libsrp, over Linux's
// libcrypto. It has the client's side of SRP-6a, as AirPort Utility signs in
// to a base station with; the server's side and libsrp's own big numbers
// stay unresolved.
//
// What is hashed, with SHA-1, as macOS's does it (PAD is as long as N):
//   k  = H(N | PAD(g))
//   x  = H(salt | H(user ":" password))
//   u  = H(PAD(A) | PAD(B))
//   S  = (B - k g^x) ^ (a + u x) mod N
//   K  = the first 40 bytes of H(S | 0) | H(S | 1), a 32-bit counter
//   M1 = H(H(N) ^ H(g) | H(user) | salt | A | B | K)
//   M2 = H(A | M1 | K)
// where S and A have no leading zeros, and B is as the server sent it.

#include "PerryAppleSRP.h"

#include <openssl/bn.h>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum { hash_size = 20, key_size = 40, secret_bits = 256, success = 0, failure = -1 };

// MARK: - Byte strings

/// libsrp's cstr, whose data and length programs read themselves.
typedef struct cstr {
    char *data;
    size_t length;
    size_t capacity;
    int references;
} cstr;

/// Zeroed before it is freed: one of them is the session key.
static void cstr_free(cstr *string) {
    if (!string || --string->references > 0) return;
    OPENSSL_clear_free(string->data, string->capacity);
    free(string);
}

/// Puts `bytes` in the string at `*out`, making one if there is none. A null
/// follows them, which the length doesn't count.
static int give(cstr **out, const uint8_t *bytes, size_t length) {
    if (!out) return success;
    char *data = OPENSSL_malloc(length + 1);
    cstr *string = *out ? *out : calloc(1, sizeof *string);
    if (!data || !string) {
        OPENSSL_free(data);
        if (string != *out) free(string);
        return failure;
    }
    memcpy(data, bytes, length);
    data[length] = 0;
    if (*out) OPENSSL_clear_free(string->data, string->capacity);
    else string->references = 1;
    string->data = data;
    string->length = length;
    string->capacity = length + 1;
    *out = string;
    return success;
}

// MARK: - A session

typedef struct method {
    const char *name;
} method;

typedef struct session {
    char *user;
    uint8_t *salt;
    size_t salt_size;
    BIGNUM *modulus, *generator;
    /// The client's secret number and public one, and the password's hash.
    BIGNUM *secret, *public, *password;
    uint8_t key[key_size], proof[hash_size];
    int has_key;
    /// The server's public number, as it sent it.
    uint8_t *peer;
    size_t peer_size;
} session;

static const method *client_method(void) {
    static const method client = {"SRP-6a client (perry)"};
    return &client;
}

static session *session_new(const method *method) { return method == client_method() ? calloc(1, sizeof(session)) : NULL; }

static int session_free(session *srp) {
    if (!srp) return success;
    free(srp->user);
    free(srp->salt);
    free(srp->peer);
    BN_free(srp->modulus);
    BN_free(srp->generator);
    BN_clear_free(srp->secret);
    BN_free(srp->public);
    BN_clear_free(srp->password);
    OPENSSL_cleanse(srp, sizeof *srp);
    free(srp);
    return success;
}

/// SHA-1 of the given bytes, one after another: pointer and size pairs, and
/// a null pointer.
static int digest(uint8_t out[hash_size], ...) {
    EVP_MD_CTX *context = EVP_MD_CTX_new();
    int ok = context && EVP_DigestInit_ex(context, EVP_sha1(), NULL);
    va_list parts;
    va_start(parts, out);
    const void *bytes;
    while ((bytes = va_arg(parts, const void *))) ok = ok && EVP_DigestUpdate(context, bytes, va_arg(parts, size_t));
    va_end(parts);
    ok = ok && EVP_DigestFinal_ex(context, out, NULL);
    EVP_MD_CTX_free(context);
    return ok;
}

/// A number's bytes, without leading zeros, or as many as `width`; freed
/// with OPENSSL_clear_free.
static uint8_t *number_bytes(const BIGNUM *number, size_t width, size_t *size) {
    *size = width ? width : (size_t)BN_num_bytes(number);
    uint8_t *bytes = OPENSSL_malloc(*size + 1);
    if (bytes && BN_bn2binpad(number, bytes, (int)*size) >= 0) return bytes;
    OPENSSL_free(bytes);
    return NULL;
}

static uint8_t *copy(const void *bytes, size_t size) {
    uint8_t *made = malloc(size + 1);
    if (made && size) memcpy(made, bytes, size);
    return made;
}

static int set_username(session *srp, const char *user) {
    if (!srp || !user) return failure;
    char *made = strdup(user);
    if (!made) return failure;
    free(srp->user);
    srp->user = made;
    return success;
}

static int set_params(session *srp, const uint8_t *modulus, int modulus_size, const uint8_t *generator, int generator_size,
                      const uint8_t *salt, int salt_size) {
    if (!srp || !modulus || !generator || modulus_size <= 0 || generator_size <= 0 || salt_size < 0 || (salt_size && !salt)) return failure;
    srp->modulus = BN_bin2bn(modulus, modulus_size, srp->modulus);
    srp->generator = BN_bin2bn(generator, generator_size, srp->generator);
    // Powers are taken in a way that needs an odd modulus.
    if (!srp->modulus || !srp->generator || !BN_is_odd(srp->modulus) || BN_is_one(srp->modulus)) return failure;
    uint8_t *made = copy(salt, (size_t)salt_size);
    if (!made) return failure;
    free(srp->salt);
    srp->salt = made;
    srp->salt_size = (size_t)salt_size;
    return success;
}

/// A = g^a mod N.
static int gen_pub(session *srp, cstr **out) {
    if (!srp || !srp->salt) return failure;
    BN_CTX *context = BN_CTX_new();
    if (!srp->secret) srp->secret = BN_new();
    if (!srp->public) srp->public = BN_new();
    int ok = context && srp->secret && srp->public && BN_priv_rand(srp->secret, secret_bits, BN_RAND_TOP_ANY, BN_RAND_BOTTOM_ANY);
    if (ok) BN_set_flags(srp->secret, BN_FLG_CONSTTIME);
    ok = ok && BN_mod_exp(srp->public, srp->generator, srp->secret, srp->modulus, context);
    BN_CTX_free(context);
    size_t size;
    uint8_t *bytes = ok ? number_bytes(srp->public, 0, &size) : NULL;
    if (!bytes) return failure;
    int result = give(out, bytes, size);
    OPENSSL_free(bytes);
    return result;
}

static int set_auth_password(session *srp, const char *password) {
    if (!srp || !password || !srp->user || !srp->salt) return failure;
    uint8_t hash[hash_size];
    int ok = digest(hash, srp->user, strlen(srp->user), ":", (size_t)1, password, strlen(password), NULL) &&
             digest(hash, srp->salt, srp->salt_size, hash, sizeof hash, NULL);
    if (ok) srp->password = BN_bin2bn(hash, sizeof hash, srp->password);
    OPENSSL_cleanse(hash, sizeof hash);
    if (!ok || !srp->password) return failure;
    BN_set_flags(srp->password, BN_FLG_CONSTTIME);
    return success;
}

/// The secret both sides reach, from the server's public number.
static BIGNUM *shared_secret(session *srp, const BIGNUM *peer, BN_CTX *context) {
    size_t width, size;
    uint8_t hash[hash_size];
    uint8_t *modulus = number_bytes(srp->modulus, 0, &width);
    if (!modulus) return NULL;
    uint8_t *generator = number_bytes(srp->generator, width, &size), *mine = number_bytes(srp->public, width, &size),
            *theirs = number_bytes(peer, width, &size);
    BIGNUM *k = NULL, *u = NULL, *base = BN_new(), *exponent = BN_secure_new(), *secret = BN_secure_new();
    if (generator && mine && theirs && base && exponent && secret) {
        if (digest(hash, modulus, width, generator, width, NULL)) k = BN_bin2bn(hash, sizeof hash, NULL);
        if (digest(hash, mine, width, theirs, width, NULL)) u = BN_bin2bn(hash, sizeof hash, NULL);
    }
    int ok = k && u && !BN_is_zero(u) && BN_mod_exp(base, srp->generator, srp->password, srp->modulus, context) &&
             BN_mod_mul(base, base, k, srp->modulus, context) && BN_mod_sub(base, peer, base, srp->modulus, context) &&
             BN_mul(exponent, u, srp->password, context) && BN_add(exponent, exponent, srp->secret);
    if (ok) BN_set_flags(exponent, BN_FLG_CONSTTIME);
    ok = ok && BN_mod_exp(secret, base, exponent, srp->modulus, context);
    OPENSSL_free(modulus);
    OPENSSL_free(generator);
    OPENSSL_free(mine);
    OPENSSL_free(theirs);
    BN_free(k);
    BN_free(u);
    BN_clear_free(base);
    BN_clear_free(exponent);
    if (ok) return secret;
    BN_clear_free(secret);
    return NULL;
}

static int compute_key(session *srp, cstr **out, const uint8_t *peer, int peer_size) {
    if (!srp || !peer || peer_size < 0 || !srp->secret || !srp->password) return failure;
    srp->has_key = 0;
    BN_CTX *context = BN_CTX_secure_new();
    BIGNUM *number = BN_bin2bn(peer, peer_size, NULL), *secret = NULL;
    // A server that sends a multiple of the modulus would know the key
    // without knowing the password.
    if (context && number && !BN_is_zero(number) && BN_cmp(number, srp->modulus) < 0) secret = shared_secret(srp, number, context);
    BN_free(number);
    BN_CTX_free(context);
    uint8_t *made = secret ? copy(peer, (size_t)peer_size) : NULL;
    size_t size = 0;
    uint8_t *bytes = made ? number_bytes(secret, 0, &size) : NULL;
    BN_clear_free(secret);
    if (!bytes) {
        free(made);
        return failure;
    }
    free(srp->peer);
    srp->peer = made;
    srp->peer_size = (size_t)peer_size;
    uint8_t blocks[hash_size * 2];
    static const uint8_t counters[2][4] = {{0, 0, 0, 0}, {0, 0, 0, 1}};
    int ok = digest(blocks, bytes, size, counters[0], (size_t)4, NULL) && digest(blocks + hash_size, bytes, size, counters[1], (size_t)4, NULL);
    memcpy(srp->key, blocks, key_size);
    OPENSSL_cleanse(blocks, sizeof blocks);
    OPENSSL_clear_free(bytes, size);
    srp->has_key = ok;
    return ok ? give(out, srp->key, key_size) : failure;
}

/// The client's proof that it knows the password.
static int respond(session *srp, cstr **out) {
    if (!srp || !srp->has_key) return failure;
    size_t modulus_size, generator_size, public_size;
    uint8_t *modulus = number_bytes(srp->modulus, 0, &modulus_size), *generator = number_bytes(srp->generator, 0, &generator_size),
            *mine = number_bytes(srp->public, 0, &public_size);
    uint8_t group[hash_size], other[hash_size], user[hash_size];
    int ok = modulus && generator && mine && digest(group, modulus, modulus_size, NULL) && digest(other, generator, generator_size, NULL) &&
             digest(user, srp->user, strlen(srp->user), NULL);
    if (ok) {
        for (int i = 0; i < hash_size; i++) group[i] ^= other[i];
        ok = digest(srp->proof, group, sizeof group, user, sizeof user, srp->salt, srp->salt_size, mine, public_size,
                    srp->peer, srp->peer_size, srp->key, sizeof srp->key, NULL);
    }
    OPENSSL_free(modulus);
    OPENSSL_free(generator);
    OPENSSL_free(mine);
    return ok ? give(out, srp->proof, sizeof srp->proof) : failure;
}

/// Whether the server's answer shows that it knows the password's verifier.
static int verify(session *srp, const uint8_t *proof, int size) {
    if (!srp || !srp->has_key || !proof || size != hash_size) return failure;
    size_t public_size;
    uint8_t expected[hash_size], *mine = number_bytes(srp->public, 0, &public_size);
    int ok = mine && digest(expected, mine, public_size, srp->proof, sizeof srp->proof, srp->key, sizeof srp->key, NULL) &&
             CRYPTO_memcmp(expected, proof, hash_size) == 0;
    OPENSSL_free(mine);
    return ok ? success : failure;
}

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    static const struct { const char *name; void *function; } functions[] = {
        {"_SRP6a_client_method", (void *)client_method},
        {"_SRP_new", (void *)session_new},
        {"_SRP_free", (void *)session_free},
        {"_SRP_set_username", (void *)set_username},
        {"_SRP_set_params", (void *)set_params},
        {"_SRP_gen_pub", (void *)gen_pub},
        {"_SRP_set_auth_password", (void *)set_auth_password},
        {"_SRP_compute_key", (void *)compute_key},
        {"_SRP_respond", (void *)respond},
        {"_SRP_verify", (void *)verify},
        {"_cstr_free", (void *)cstr_free},
    };
    for (size_t i = 0; i < sizeof functions / sizeof *functions; i++)
        if (strcmp(name, functions[i].name) == 0) return functions[i].function;
    return NULL;
}
