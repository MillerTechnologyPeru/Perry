// Turnstile: signing in with AppleSRP, as AirPort Utility does to a base
// station. The fixture plays the server too, with its own arithmetic, so
// what both sides reach can be compared.

#import <CommonCrypto/CommonCrypto.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>

// MARK: The framework, which has no header

/// What its functions return, read as AirPort Utility reads it.
typedef struct { uint8_t *data; size_t length; } Bytes;

static const void *(*client_method)(void);
static void *(*srp_new)(const void *method);
static int (*srp_free)(void *srp);
static int (*srp_set_username)(void *srp, const char *user);
static int (*srp_set_params)(void *srp, const uint8_t *n, int n_size, const uint8_t *g, int g_size, const uint8_t *salt, int salt_size);
static int (*srp_gen_pub)(void *srp, Bytes **out);
static int (*srp_set_auth_password)(void *srp, const char *password);
static int (*srp_compute_key)(void *srp, Bytes **out, const uint8_t *peer, int size);
static int (*srp_respond)(void *srp, Bytes **out);
static int (*srp_verify)(void *srp, const uint8_t *proof, int size);
static void (*cstr_release)(Bytes *string);

static BOOL load(void) {
    void *library = dlopen("/System/Library/PrivateFrameworks/AppleSRP.framework/AppleSRP", RTLD_NOW);
    struct { void **function; const char *name; } functions[] = {
        {(void **)&client_method, "SRP6a_client_method"}, {(void **)&srp_new, "SRP_new"}, {(void **)&srp_free, "SRP_free"},
        {(void **)&srp_set_username, "SRP_set_username"}, {(void **)&srp_set_params, "SRP_set_params"}, {(void **)&srp_gen_pub, "SRP_gen_pub"},
        {(void **)&srp_set_auth_password, "SRP_set_auth_password"}, {(void **)&srp_compute_key, "SRP_compute_key"},
        {(void **)&srp_respond, "SRP_respond"}, {(void **)&srp_verify, "SRP_verify"}, {(void **)&cstr_release, "cstr_free"},
    };
    for (size_t i = 0; library && i < sizeof functions / sizeof *functions; i++) *functions[i].function = dlsym(library, functions[i].name);
    return library && client_method && cstr_release;
}

// MARK: The server's arithmetic

enum { most = 16 };   // 64-bit words, for 1024 bits

typedef struct { uint64_t word[most]; } Number;
typedef struct { Number n; int words; } Modulus;

static Number number(const uint8_t *bytes, size_t size) {
    Number made = {{0}};
    for (size_t i = 0; i < size; i++) made.word[(size - 1 - i) / 8] |= (uint64_t)bytes[i] << ((size - 1 - i) % 8 * 8);
    return made;
}

/// As many bytes as the modulus has, or as the number needs.
static NSData *bytes(Number value, int words, BOOL padded) {
    uint8_t all[most * 8];
    size_t size = (size_t)words * 8, start = 0;
    for (size_t i = 0; i < size; i++) all[size - 1 - i] = (uint8_t)(value.word[i / 8] >> (i % 8 * 8));
    while (!padded && start < size && !all[start]) start++;
    return [NSData dataWithBytes:all + start length:size - start];
}

static BOOL reduce(Number *value, BOOL carry, const Modulus *m) {
    if (!carry)
        for (int i = m->words - 1; i >= 0; i--) {
            if (value->word[i] < m->n.word[i]) return NO;
            if (value->word[i] > m->n.word[i]) break;
        }
    unsigned __int128 borrow = 0;
    for (int i = 0; i < m->words; i++) {
        unsigned __int128 difference = (unsigned __int128)value->word[i] - m->n.word[i] - borrow;
        value->word[i] = (uint64_t)difference;
        borrow = difference >> 64 & 1;
    }
    return YES;
}

static Number add(Number a, Number b, const Modulus *m) {
    unsigned __int128 carry = 0;
    for (int i = 0; i < m->words; i++) {
        carry += (unsigned __int128)a.word[i] + b.word[i];
        a.word[i] = (uint64_t)carry;
        carry >>= 64;
    }
    reduce(&a, carry != 0, m);
    return a;
}

static Number multiply(Number a, Number b, const Modulus *m) {
    Number result = {{0}};
    for (int bit = m->words * 64 - 1; bit >= 0; bit--) {
        result = add(result, result, m);
        if (b.word[bit / 64] >> (bit % 64) & 1) result = add(result, a, m);
    }
    return result;
}

static Number power(Number base, Number exponent, const Modulus *m) {
    Number result = {{1}};
    BOOL started = NO;
    for (int bit = m->words * 64 - 1; bit >= 0; bit--) {
        if (started) result = multiply(result, result, m);
        if (exponent.word[bit / 64] >> (bit % 64) & 1) {
            result = multiply(result, base, m);
            started = YES;
        }
    }
    return result;
}

static NSData *hash(NSArray<NSData *> *parts) {
    CC_SHA1_CTX context;
    uint8_t digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1_Init(&context);
    for (NSData *part in parts) CC_SHA1_Update(&context, part.bytes, (CC_LONG)part.length);
    CC_SHA1_Final(digest, &context);
    return [NSData dataWithBytes:digest length:sizeof digest];
}

static NSData *text(const char *string) { return [NSData dataWithBytes:string length:strlen(string)]; }
static Number hashed(NSArray<NSData *> *parts) { return number(hash(parts).bytes, CC_SHA1_DIGEST_LENGTH); }
static NSData *given(Bytes *string) { return string ? [NSData dataWithBytes:string->data length:string->length] : nil; }

// MARK: Signing in

static const uint8_t salt[16] = {0, 0x3c, 0x91, 0x5e, 0x7a, 0x10, 0xd4, 0x66, 0x28, 0xb9, 0xef, 0x03, 0x52, 0xc7, 0x8a, 0};

typedef struct {
    int codes[6];   // of each call, in turn
    size_t sizes[3];   // the public number, the key and the proof
    BOOL key, proof, accepted, refused;
    BOOL shortA, shortB, shortS;
} Visit;

/// One sign-in with `password`, to a server whose password is "turnstile"
/// and whose secret number is `secret`.
static Visit visit(const Modulus *m, const char *password, uint64_t secret, BOOL padded) {
    Visit visit = {{0}};
    NSData *n = bytes(m->n, m->words, NO), *g = [NSData dataWithBytes:"\2" length:1], *s = [NSData dataWithBytes:salt length:sizeof salt];
    NSMutableData *wide = [NSMutableData dataWithLength:n.length];
    ((uint8_t *)wide.mutableBytes)[n.length - 1] = 2;
    Number x = hashed(@[s, hash(@[text("admin:turnstile")])]), v = power((Number){{2}}, x, m), k = hashed(@[n, wide]), b = {{secret}};
    Number theirs = add(multiply(k, v, m), power((Number){{2}}, b, m), m);
    NSData *sent = bytes(theirs, m->words, padded);

    void *srp = srp_new(client_method());
    Bytes *a = NULL, *key = NULL, *proof = NULL;
    visit.codes[0] = srp_set_username(srp, "admin");
    visit.codes[1] = srp_set_params(srp, n.bytes, (int)n.length, g.bytes, 1, salt, sizeof salt);
    visit.codes[2] = srp_gen_pub(srp, &a);
    visit.codes[3] = srp_set_auth_password(srp, password);
    visit.codes[4] = srp_compute_key(srp, &key, sent.bytes, (int)sent.length);
    visit.codes[5] = srp_respond(srp, &proof);
    NSData *A = given(a), *K = given(key), *M = given(proof);
    visit.sizes[0] = A.length;
    visit.sizes[1] = K.length;
    visit.sizes[2] = M.length;

    Number public = number(A.bytes, A.length), u = hashed(@[bytes(public, m->words, YES), bytes(theirs, m->words, YES)]);
    NSData *S = bytes(power(multiply(public, power(v, u, m), m), b, m), m->words, NO);
    NSMutableData *expected = [NSMutableData data];
    for (uint8_t counter = 0; counter < 2; counter++) [expected appendData:hash(@[S, [NSData dataWithBytes:(uint8_t[]){0, 0, 0, counter} length:4]])];
    NSMutableData *group = [hash(@[n]) mutableCopy];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) ((uint8_t *)group.mutableBytes)[i] ^= ((const uint8_t *)hash(@[g]).bytes)[i];
    NSData *M1 = hash(@[group, hash(@[text("admin")]), s, A, sent, expected]);
    visit.key = [K isEqual:expected];
    visit.proof = [M isEqual:M1];

    // The server's answer, and one that isn't.
    NSMutableData *answer = [hash(@[A, M1, expected]) mutableCopy];
    visit.accepted = srp_verify(srp, answer.bytes, (int)answer.length) == 0;
    ((uint8_t *)answer.mutableBytes)[0] ^= 1;
    visit.refused = srp_verify(srp, answer.bytes, (int)answer.length) != 0;
    visit.shortA = A.length < n.length;
    visit.shortB = bytes(theirs, m->words, NO).length < n.length;
    visit.shortS = S.length < n.length;
    cstr_release(a);
    cstr_release(key);
    cstr_release(proof);
    srp_free(srp);
    return visit;
}

static const char *yes(BOOL value) { return value ? "yes" : "no"; }

static void show(const char *title, Visit v) {
    printf("%s: returned %d %d %d %d %d %d, the key is %zu bytes and the proof %zu\n", title, v.codes[0], v.codes[1], v.codes[2], v.codes[3],
           v.codes[4], v.codes[5], v.sizes[1], v.sizes[2]);
    printf("  same key: %s, proof right: %s, server accepted: %s, another refused: %s\n", yes(v.key), yes(v.proof), yes(v.accepted), yes(v.refused));
}

static Modulus modulus(const char *hex) {
    uint8_t all[most * 8];
    size_t size = strlen(hex) / 2;
    for (size_t i = 0; i < size; i++) {
        unsigned byte;
        sscanf(hex + i * 2, "%2x", &byte);
        all[i] = (uint8_t)byte;
    }
    return (Modulus){number(all, size), (int)size / 8};
}

/// Public numbers a server mustn't send.
static void refused(const Modulus *m) {
    Number more = m->n;
    more.word[0] += 4;
    NSData *n = bytes(m->n, m->words, YES);
    struct { const char *title; NSData *sent; } cases[] = {
        {"zero", [NSMutableData dataWithLength:n.length]}, {"nothing", [NSData data]}, {"the modulus", n}, {"more than it", bytes(more, m->words, YES)},
    };
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
        void *srp = srp_new(client_method());
        Bytes *a = NULL, *key = NULL;
        srp_set_username(srp, "admin");
        srp_set_params(srp, n.bytes, (int)n.length, (const uint8_t *)"\2", 1, salt, sizeof salt);
        srp_gen_pub(srp, &a);
        srp_set_auth_password(srp, "turnstile");
        int code = srp_compute_key(srp, &key, cases[i].sent.bytes ?: (const uint8_t *)"", (int)cases[i].sent.length);
        printf("a server that sends %s: %d, key: %s\n", cases[i].title, code, yes(key != NULL));
        cstr_release(a);
        srp_free(srp);
    }
}

int main(void) {
    @autoreleasepool {
        if (!load()) {
            printf("no AppleSRP\n");
            return 1;
        }
        // RFC 5054's 1024-bit group.
        Modulus large = modulus("EEAF0AB9ADB38DD69C33F80AFA8FC5E86072618775FF3C0B9EA2314C9C256576D674DF7496EA81D3383B4813D692C6E0E0D5D8E250B98BE48E495C1D6089DAD1"
                                "5DC7D7B46154D6B6CE8EF4AD69B15D4982559B297BCF1885C529F566660E57EC68EDBC3C05726CC02FD4CBF4976EAA9AFD5138FE8376435B9FC61D2FC0EB06E3");
        show("the right password", visit(&large, "turnstile", 0x8f3b29c4d1e65a07, YES));
        show("a wrong password", visit(&large, "Turnstile", 0x8f3b29c4d1e65a07, YES));
        show("an empty password", visit(&large, "", 0x8f3b29c4d1e65a07, YES));
        refused(&large);

        // A small group, for numbers that start with a zero byte, which some
        // hashes leave out and others pad: one in 256 of each kind.
        Modulus small = modulus("FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFDC7");
        enum { visits = 400 };
        __block int agreed = 0;
        for (int i = 0; i < visits; i++) @autoreleasepool {
            Visit each = visit(&small, "turnstile", 0x1d872b41c9e35f60 + (uint64_t)i, i & 1);
            agreed += each.key && each.proof && each.accepted && each.refused;
        }
        printf("%d of %d visits with a small group agreed\n", agreed, visits);
        int found = 0;
        for (uint64_t secret = 1000; found < 4; secret++) @autoreleasepool {
            // Only the server's number needs to be tried for.
            Number x = hashed(@[[NSData dataWithBytes:salt length:sizeof salt], hash(@[text("admin:turnstile")])]);
            static Number kv;
            static BOOL made;
            if (!made) {
                NSMutableData *wide = [NSMutableData dataWithLength:64];
                ((uint8_t *)wide.mutableBytes)[63] = 2;
                kv = multiply(hashed(@[bytes(small.n, small.words, YES), wide]), power((Number){{2}}, x, &small), &small);
                made = YES;
            }
            Number theirs = add(kv, power((Number){{2}}, (Number){{secret}}, &small), &small);
            if (bytes(theirs, small.words, NO).length == 64) continue;
            Visit each = visit(&small, "turnstile", secret, found & 1);
            printf("a short number from the server, %s: key %s, proof %s\n", found & 1 ? "padded" : "not padded", yes(each.key), yes(each.proof));
            found++;
        }
    }
    return 0;
}
