// Mac OS X's libcrypto 0.9.7 as BitTorrent clients of its time call it
// (Transmission 2.42's libtransmission): SHA-1, base64 through BIOs, RC4,
// a Diffie-Hellman exchange whose structure the program fills in, random
// bytes and error strings. Declared here as 0.9.7's headers had them.
#include "darwin.h"

int memcmp(const void *, const void *, size_t);

typedef struct bignum_st BIGNUM;
typedef struct bio_st BIO;
typedef struct bio_method_st BIO_METHOD;

// 0.9.7's struct dh_st, as far as programs reach into it.
typedef struct {
    int pad, version;
    BIGNUM *p, *g;
    long length;
    BIGNUM *pub_key, *priv_key;
} DH;

typedef struct { int length; char *data; int max; } BUF_MEM;
typedef struct { unsigned int x, y, data[256]; } RC4_KEY;
typedef struct { unsigned int h0, h1, h2, h3, h4, Nl, Nh, data[16]; unsigned int num; } SHA_CTX;

int SHA1_Init(SHA_CTX *);
int SHA1_Update(SHA_CTX *, const void *, size_t);
int SHA1_Final(unsigned char *, SHA_CTX *);
BIO_METHOD *BIO_f_base64(void);
BIO_METHOD *BIO_s_mem(void);
BIO *BIO_new(BIO_METHOD *);
BIO *BIO_new_mem_buf(void *, int);
BIO *BIO_push(BIO *, BIO *);
int BIO_write(BIO *, const void *, int);
int BIO_read(BIO *, void *, int);
long BIO_ctrl(BIO *, int, long, void *);
void BIO_free_all(BIO *);
BIGNUM *BN_new(void);
void BN_free(BIGNUM *);
BIGNUM *BN_bin2bn(const unsigned char *, int, BIGNUM *);
int BN_bn2bin(const BIGNUM *, unsigned char *);
int BN_num_bits(const BIGNUM *);
int BN_rand(BIGNUM *, int, int, int);
DH *DH_new(void);
void DH_free(DH *);
int DH_generate_key(DH *);
int DH_compute_key(unsigned char *, const BIGNUM *, DH *);
void RC4_set_key(RC4_KEY *, int, const unsigned char *);
void RC4(RC4_KEY *, unsigned long, const unsigned char *, unsigned char *);
int RAND_pseudo_bytes(unsigned char *, int);
unsigned long ERR_get_error(void);
void ERR_error_string_n(unsigned long, char *, size_t);

#define BIO_CTRL_FLUSH 11
#define BIO_C_GET_BUF_MEM_PTR 115

static void hex(const char *label, const unsigned char *bytes, int count) {
    printf("%s ", label);
    for (int i = 0; i < count; i++)
        printf("%02x", bytes[i]);
    printf("\n");
}

// BitTorrent's message stream encryption prime, and its generator.
static const unsigned char prime[96] = {
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xC9, 0x0F, 0xDA, 0xA2, 0x21, 0x68, 0xC2, 0x34,
    0xC4, 0xC6, 0x62, 0x8B, 0x80, 0xDC, 0x1C, 0xD1, 0x29, 0x02, 0x4E, 0x08, 0x8A, 0x67, 0xCC, 0x74,
    0x02, 0x0B, 0xBE, 0xA6, 0x3B, 0x13, 0x9B, 0x22, 0x51, 0x4A, 0x08, 0x79, 0x8E, 0x34, 0x04, 0xDD,
    0xEF, 0x95, 0x19, 0xB3, 0xCD, 0x3A, 0x43, 0x1B, 0x30, 0x2B, 0x0A, 0x6D, 0xF2, 0x5F, 0x14, 0x37,
    0x4F, 0xE1, 0x35, 0x6D, 0x6D, 0x51, 0xC2, 0x45, 0xE4, 0x85, 0xB5, 0x76, 0x62, 0x5E, 0x7E, 0xC6,
    0xF4, 0x4C, 0x42, 0xE9, 0xA6, 0x3A, 0x36, 0x21, 0x00, 0x00, 0x00, 0x00, 0x00, 0x09, 0x05, 0x63,
};
static const unsigned char generator[1] = {2};

/// A party as Transmission makes one: the prime and generator set in the
/// structure, a 160-bit private key of its own, then the public key.
static DH *party(int ownPrivateKey) {
    DH *dh = DH_new();
    dh->p = BN_bin2bn(prime, sizeof(prime), 0);
    dh->g = BN_bin2bn(generator, sizeof(generator), 0);
    if (ownPrivateKey) {
        dh->priv_key = BN_new();
        BN_rand(dh->priv_key, 160, -1, 0);
    }
    return DH_generate_key(dh) ? dh : 0;
}

int main(void) {
    SHA_CTX sha;
    unsigned char digest[20];
    SHA1_Init(&sha);
    SHA1_Update(&sha, "abc", 3);
    SHA1_Final(digest, &sha);
    hex("sha1", digest, 20);

    BIO *encoder = BIO_push(BIO_new(BIO_f_base64()), BIO_new(BIO_s_mem()));
    BIO_write(encoder, "hello, world", 12);
    BIO_ctrl(encoder, BIO_CTRL_FLUSH, 0, 0);
    BUF_MEM *encoded = 0;
    BIO_ctrl(encoder, BIO_C_GET_BUF_MEM_PTR, 0, &encoded);
    printf("base64 %.*s", encoded->length, encoded->data);
    BIO_free_all(encoder);
    char text[] = "aGVsbG8sIHdvcmxk\n";
    BIO *decoder = BIO_push(BIO_new(BIO_f_base64()), BIO_new_mem_buf(text, (int)strlen(text)));
    char decoded[32] = {0};
    int length = BIO_read(decoder, decoded, sizeof(decoded) - 1);
    printf("decoded %d %s\n", length, decoded);
    BIO_free_all(decoder);

    RC4_KEY key;
    unsigned char cipher[9];
    RC4_set_key(&key, 3, (const unsigned char *)"Key");
    RC4(&key, 9, (const unsigned char *)"Plaintext", cipher);
    hex("rc4", cipher, 9);

    DH *alice = party(1), *bob = party(0);
    if (!alice || !bob) {
        printf("dh: no keys\n");
        return 1;
    }
    unsigned char alicePublic[96], bobPublic[96], aliceSecret[96], bobSecret[96];
    int alicePublicLength = BN_bn2bin(alice->pub_key, alicePublic), bobPublicLength = BN_bn2bin(bob->pub_key, bobPublic);
    BIGNUM *fromBob = BN_bin2bn(bobPublic, bobPublicLength, 0), *fromAlice = BN_bin2bn(alicePublic, alicePublicLength, 0);
    int aliceLength = DH_compute_key(aliceSecret, fromBob, alice), bobLength = DH_compute_key(bobSecret, fromAlice, bob);
    printf("dh: private bits %d %d, public bits at most 768 %d, secrets match %d\n", BN_num_bits(alice->priv_key) <= 160,
           bob->priv_key != 0, BN_num_bits(alice->pub_key) <= 768 && BN_num_bits(bob->pub_key) <= 768,
           aliceLength > 0 && aliceLength == bobLength && memcmp(aliceSecret, bobSecret, (size_t)aliceLength) == 0);
    BN_free(fromBob);
    BN_free(fromAlice);
    DH_free(alice);
    DH_free(bob);

    unsigned char random[16] = {0};
    int randomResult = RAND_pseudo_bytes(random, sizeof(random)), zeros = 0;
    for (int i = 0; i < 16; i++)
        zeros += random[i] == 0;
    printf("rand %d, not all zero %d\n", randomResult, zeros < 16);

    char error[128] = {0};
    unsigned long code = ERR_get_error();
    ERR_error_string_n(code, error, sizeof(error));
    printf("err %lu, string %d\n", code, error[0] != 0);
    return 0;
}
