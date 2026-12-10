/*
 * Simer Android 1.3.4 Native Core (libsimer_core.so)
 * Pure-C NDK FFI library exporting identical Crypto & Cloud Shield symbols as Windows simer_core.dll:
 *  - Reuses simer_shield_crypto.h (FIPS 180-4 SHA-256, HMAC-SHA256, RFC 8439 ChaCha20-Poly1305)
 *  - Pure-C MD5, SHA-1, SHA-512, generic HMAC (algId 1=MD5, 2=SHA1, 3=SHA256, 4=SHA512)
 *  - Pure-C AES-128/192/256 CBC & NIST SP 800-38D AES-GCM
 *  - /dev/urandom CSPRNG
 *  - APK signing certificate SHA-256 verification before reconstructing 4-share Cloud Shield key
 *    (fail-closed on mismatch, zero LSPosed/Root silent crash watchdog)
 */

#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#include "simer_shield_crypto.h"

#if defined(__has_include)
#  if __has_include("simer_android_keys.h")
#    include "simer_android_keys.h"
#  endif
#endif

#ifndef SIMER_KEYS_GENERATED
#  define SIMER_MASTER_KEY_LEN 32u
#  define SIMER_ENDPOINTS_LEN 1u
static const uint8_t SIMER_CERT_PAD[32] = {0};
static const uint8_t SIMER_CERT_MASKED[32] = {0};
static const uint8_t SIMER_KEY_SHARE_0[32] = {0};
static const uint8_t SIMER_KEY_SHARE_1[32] = {0};
static const uint8_t SIMER_KEY_SHARE_2[32] = {0};
static const uint8_t SIMER_KEY_SHARE_3[32] = {0};
static const uint8_t SIMER_EP_MASK[1] = {0};
static const uint8_t SIMER_EP_MASKED[1] = {0};
#endif

#if defined(__GNUC__) || defined(__clang__)
#  define SIMER_EXPORT __attribute__((visibility("default")))
#else
#  define SIMER_EXPORT
#endif

/* ============================================================================
 * 1. Utility & Certificate Verification State
 * ============================================================================ */

static uint8_t g_verified_cert[32];
static volatile int g_cert_verified = 0;

static void bytes_to_hex_lower(const uint8_t *in, size_t len, char *out) {
    static const char hex[] = "0123456789abcdef";
    for (size_t i = 0; i < len; i++) {
        out[i * 2]     = hex[(in[i] >> 4) & 0x0f];
        out[i * 2 + 1] = hex[in[i] & 0x0f];
    }
    out[len * 2] = '\0';
}

static int reconstruct_master_key(uint8_t out_key[64], size_t *out_len) {
#ifndef SIMER_KEYS_GENERATED
    (void)out_key;
    (void)out_len;
    return -1;
#else
    if (!g_cert_verified) return -2;
    uint8_t expected[32];
    for (size_t i = 0; i < 32; i++) {
        expected[i] = SIMER_CERT_MASKED[i] ^ SIMER_CERT_PAD[i];
    }
    int match = s_ct_memeq(g_verified_cert, expected, 32);
    s_secure_zero(expected, sizeof(expected));
    if (!match) return -3;

    for (size_t i = 0; i < SIMER_MASTER_KEY_LEN; i++) {
        out_key[i] = (uint8_t)(SIMER_KEY_SHARE_0[i] ^
                               SIMER_KEY_SHARE_1[i] ^
                               SIMER_KEY_SHARE_2[i] ^
                               SIMER_KEY_SHARE_3[i] ^
                               g_verified_cert[i % 32]);
    }
    *out_len = SIMER_MASTER_KEY_LEN;
    return 0;
#endif
}

SIMER_EXPORT void simer_free(void *ptr) {
    if (ptr) free(ptr);
}

SIMER_EXPORT int32_t simer_android_set_cert_sha256(const uint8_t *sha32) {
    if (!sha32) return -1;
#ifndef SIMER_KEYS_GENERATED
    memcpy(g_verified_cert, sha32, 32);
    g_cert_verified = 0;
    return -2;
#else
    uint8_t expected[32];
    for (size_t i = 0; i < 32; i++) {
        expected[i] = SIMER_CERT_MASKED[i] ^ SIMER_CERT_PAD[i];
    }
    int ok = s_ct_memeq(sha32, expected, 32);
    s_secure_zero(expected, sizeof(expected));
    if (ok) {
        memcpy(g_verified_cert, sha32, 32);
        g_cert_verified = 1;
        return 0;
    }
    s_secure_zero(g_verified_cert, sizeof(g_verified_cert));
    g_cert_verified = 0;
    return -3;
#endif
}

/* ============================================================================
 * 2. Pure-C MD5 (RFC 1321)
 * ============================================================================ */

static const uint32_t S_MD5_K[64] = {
    0xd76aa478u,0xe8c7b756u,0x242070dbu,0xc1bdceeeu,0xf57c0fafu,0x4787c62au,0xa8304613u,0xfd469501u,
    0x698098d8u,0x8b44f7afu,0xffff5bb1u,0x895cd7beu,0x6b901122u,0xfd987193u,0xa679438eu,0x49b40821u,
    0xf61e2562u,0xc040b340u,0x265e5a51u,0xe9b6c7aau,0xd62f105du,0x02441453u,0xd8a1e681u,0xe7d3fbc8u,
    0x21e1cde6u,0xc33707d6u,0xf4d50d87u,0x455a14edu,0xa9e3e905u,0xfcefa3f8u,0x676f02d9u,0x8d2a4c8au,
    0xfffa3942u,0x8771f681u,0x6d9d6122u,0xfde5380cu,0xa4beea44u,0x4bdecfa9u,0xf6bb4b60u,0xbebfbc70u,
    0x289b7ec6u,0xeaa127fau,0xd4ef3085u,0x04881d05u,0xd9d4d039u,0xe6db99e5u,0x1fa27cf8u,0xc4ac5665u,
    0xf4292244u,0x432aff97u,0xab9423a7u,0xfc93a039u,0x655b59c3u,0x8f0ccc92u,0xffeff47du,0x85845dd1u,
    0x6fa87e4fu,0xfe2ce6e0u,0xa3014314u,0x4e0811a1u,0xf7537e82u,0xbd3af235u,0x2ad7d2bbu,0xeb86d391u
};
static const uint8_t S_MD5_S[64] = {
    7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,
    5, 9,14,20,5, 9,14,20,5, 9,14,20,5, 9,14,20,
    4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,
    6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21
};

static void md5_block(uint32_t st[4], const uint8_t blk[64]) {
    uint32_t m[16];
    for (int i = 0; i < 16; i++) m[i] = s_rd32le(blk + i * 4);
    uint32_t a = st[0], b = st[1], c = st[2], d = st[3];
    for (int i = 0; i < 64; i++) {
        uint32_t f, g;
        if (i < 16)      { f = (b & c) | ((~b) & d); g = (uint32_t)i; }
        else if (i < 32) { f = (d & b) | ((~d) & c); g = (uint32_t)((5 * i + 1) & 15); }
        else if (i < 48) { f = b ^ c ^ d;            g = (uint32_t)((3 * i + 5) & 15); }
        else             { f = c ^ (b | (~d));       g = (uint32_t)((7 * i) & 15); }
        uint32_t tmp = d;
        d = c;
        c = b;
        b = b + s_rotl32(a + f + S_MD5_K[i] + m[g], S_MD5_S[i]);
        a = tmp;
    }
    st[0] += a; st[1] += b; st[2] += c; st[3] += d;
}

static void simer_md5(const uint8_t *data, size_t len, uint8_t out[16]) {
    uint32_t st[4] = {0x67452301u, 0xefcdab89u, 0x98badcfeu, 0x10325476u};
    uint8_t buf[64];
    size_t pos = 0;
    while (pos + 64 <= len) {
        md5_block(st, data + pos);
        pos += 64;
    }
    size_t rem = len - pos;
    memset(buf, 0, sizeof(buf));
    if (rem > 0) memcpy(buf, data + pos, rem);
    buf[rem] = 0x80u;
    if (rem >= 56) {
        md5_block(st, buf);
        memset(buf, 0, sizeof(buf));
    }
    s_wr64le(buf + 56, (uint64_t)len * 8ULL);
    md5_block(st, buf);
    for (int i = 0; i < 4; i++) s_wr32le(out + i * 4, st[i]);
}

/* ============================================================================
 * 3. Pure-C SHA-1 (FIPS 180-4)
 * ============================================================================ */

static void sha1_block(uint32_t st[5], const uint8_t blk[64]) {
    uint32_t w[80];
    for (int i = 0; i < 16; i++) {
        w[i] = ((uint32_t)blk[i * 4] << 24)
             | ((uint32_t)blk[i * 4 + 1] << 16)
             | ((uint32_t)blk[i * 4 + 2] << 8)
             | ((uint32_t)blk[i * 4 + 3]);
    }
    for (int i = 16; i < 80; i++) {
        w[i] = s_rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    uint32_t a = st[0], b = st[1], c = st[2], d = st[3], e = st[4];
    for (int i = 0; i < 80; i++) {
        uint32_t f, k;
        if (i < 20)      { f = (b & c) | ((~b) & d);           k = 0x5a827999u; }
        else if (i < 40) { f = b ^ c ^ d;                      k = 0x6ed9eba1u; }
        else if (i < 60) { f = (b & c) | (b & d) | (c & d);    k = 0x8f1bbcdcu; }
        else             { f = b ^ c ^ d;                      k = 0xca62c1d6u; }
        uint32_t tmp = s_rotl32(a, 5) + f + e + k + w[i];
        e = d; d = c; c = s_rotl32(b, 30); b = a; a = tmp;
    }
    st[0] += a; st[1] += b; st[2] += c; st[3] += d; st[4] += e;
}

static void simer_sha1(const uint8_t *data, size_t len, uint8_t out[20]) {
    uint32_t st[5] = {0x67452301u, 0xefcdab89u, 0x98badcfeu, 0x10325476u, 0xc3d2e1f0u};
    uint8_t buf[64];
    size_t pos = 0;
    while (pos + 64 <= len) {
        sha1_block(st, data + pos);
        pos += 64;
    }
    size_t rem = len - pos;
    memset(buf, 0, sizeof(buf));
    if (rem > 0) memcpy(buf, data + pos, rem);
    buf[rem] = 0x80u;
    if (rem >= 56) {
        sha1_block(st, buf);
        memset(buf, 0, sizeof(buf));
    }
    uint64_t bitlen = (uint64_t)len * 8ULL;
    for (int j = 0; j < 8; j++) buf[56 + j] = (uint8_t)((bitlen >> ((7 - j) * 8)) & 0xffu);
    sha1_block(st, buf);
    for (int i = 0; i < 5; i++) {
        out[i * 4]     = (uint8_t)((st[i] >> 24) & 0xffu);
        out[i * 4 + 1] = (uint8_t)((st[i] >> 16) & 0xffu);
        out[i * 4 + 2] = (uint8_t)((st[i] >> 8) & 0xffu);
        out[i * 4 + 3] = (uint8_t)(st[i] & 0xffu);
    }
}

/* ============================================================================
 * 4. Pure-C SHA-512 (FIPS 180-4)
 * ============================================================================ */

static inline uint64_t s_rotr64(uint64_t x, unsigned n) {
    return (x >> n) | (x << (64u - n));
}

static const uint64_t S_SHA512_K[80] = {
    0x428a2f98d728ae22ULL,0x7137449123ef65cdULL,0xb5c0fbcfec4d3b2fULL,0xe9b5dba58189dbbcULL,
    0x3956c25bf348b538ULL,0x59f111f1b605d019ULL,0x923f82a4af194f9bULL,0xab1c5ed5da6d8118ULL,
    0xd807aa98a3030242ULL,0x12835b0145706fbeULL,0x243185be4ee4b28cULL,0x550c7dc3d5ffb4e2ULL,
    0x72be5d74f27b896fULL,0x80deb1fe3b1696b1ULL,0x9bdc06a725c71235ULL,0xc19bf174cf692694ULL,
    0xe49b69c19ef14ad2ULL,0xefbe4786384f25e3ULL,0x0fc19dc68b8cd5b5ULL,0x240ca1cc77ac9c65ULL,
    0x2de92c6f592b0275ULL,0x4a7484aa6ea6e483ULL,0x5cb0a9dcbd41fbd4ULL,0x76f988da831153b5ULL,
    0x983e5152ee66dfabULL,0xa831c66d2db43210ULL,0xb00327c898fb213fULL,0xbf597fc7beef0ee4ULL,
    0xc6e00bf33da88fc2ULL,0xd5a79147930aa725ULL,0x06ca6351e003826fULL,0x142929670a0e6e70ULL,
    0x27b70a8546d22ffcULL,0x2e1b21385c26c926ULL,0x4d2c6dfc5ac42aedULL,0x53380d139d95b3dfULL,
    0x650a73548baf63deULL,0x766a0abb3c77b2a8ULL,0x81c2c92e47edaee6ULL,0x92722c851482353bULL,
    0xa2bfe8a14cf10364ULL,0xa81a664bbc423001ULL,0xc24b8b70d0f89791ULL,0xc76c51a30654be30ULL,
    0xd192e819d6ef5218ULL,0xd69906245565a910ULL,0xf40e35855771202aULL,0x106aa07032bbd1b8ULL,
    0x19a4c116b8d2d0c8ULL,0x1e376c085141ab53ULL,0x2748774cdf8eeb99ULL,0x34b0bcb5e19b48a8ULL,
    0x391c0cb3c5c95a63ULL,0x4ed8aa4ae3418acbULL,0x5b9cca4f7763e373ULL,0x682e6ff3d6b2b8a3ULL,
    0x748f82ee5defb2fcULL,0x78a5636f43172f60ULL,0x84c87814a1f0ab72ULL,0x8cc702081a6439ecULL,
    0x90befffa23631e28ULL,0xa4506cebde82bde9ULL,0xbef9a3f7b2c67915ULL,0xc67178f2e372532bULL,
    0xca273eceea26619cULL,0xd186b8c721c0c207ULL,0xeada7dd6cde0eb1eULL,0xf57d4f7fee6ed178ULL,
    0x06f067aa72176fbaULL,0x0a637dc5a2c898a6ULL,0x113f9804bef90daeULL,0x1b710b35131c471bULL,
    0x28db77f523047d84ULL,0x32caab7b40c72493ULL,0x3c9ebe0a15c9bebcULL,0x431d67c49c100d4cULL,
    0x4cc5d4becb3e42b6ULL,0x597f299cfc657e2aULL,0x5fcb6fab3ad6faecULL,0x6c44198c4a475817ULL
};

static void sha512_block(uint64_t st[8], const uint8_t blk[128]) {
    uint64_t w[80];
    for (int i = 0; i < 16; i++) {
        uint64_t v = 0;
        for (int j = 0; j < 8; j++) v = (v << 8) | blk[i * 8 + j];
        w[i] = v;
    }
    for (int i = 16; i < 80; i++) {
        uint64_t s0 = s_rotr64(w[i - 15], 1) ^ s_rotr64(w[i - 15], 8) ^ (w[i - 15] >> 7);
        uint64_t s1 = s_rotr64(w[i - 2], 19) ^ s_rotr64(w[i - 2], 61) ^ (w[i - 2] >> 6);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    uint64_t a = st[0], b = st[1], c = st[2], d = st[3];
    uint64_t e = st[4], f = st[5], g = st[6], h = st[7];
    for (int i = 0; i < 80; i++) {
        uint64_t S1 = s_rotr64(e, 14) ^ s_rotr64(e, 18) ^ s_rotr64(e, 41);
        uint64_t ch = (e & f) ^ ((~e) & g);
        uint64_t t1 = h + S1 + ch + S_SHA512_K[i] + w[i];
        uint64_t S0 = s_rotr64(a, 28) ^ s_rotr64(a, 34) ^ s_rotr64(a, 39);
        uint64_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint64_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    st[0] += a; st[1] += b; st[2] += c; st[3] += d;
    st[4] += e; st[5] += f; st[6] += g; st[7] += h;
}

static void simer_sha512(const uint8_t *data, size_t len, uint8_t out[64]) {
    uint64_t st[8] = {
        0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL, 0x3c6ef372fe94f82bULL, 0xa54ff53a5f1d36f1ULL,
        0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL, 0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL
    };
    uint8_t buf[128];
    size_t pos = 0;
    while (pos + 128 <= len) {
        sha512_block(st, data + pos);
        pos += 128;
    }
    size_t rem = len - pos;
    memset(buf, 0, sizeof(buf));
    if (rem > 0) memcpy(buf, data + pos, rem);
    buf[rem] = 0x80u;
    if (rem >= 112) {
        sha512_block(st, buf);
        memset(buf, 0, sizeof(buf));
    }
    uint64_t bit_hi = (uint64_t)len >> 61;
    uint64_t bit_lo = (uint64_t)len << 3;
    for (int j = 0; j < 8; j++) buf[112 + j] = (uint8_t)((bit_hi >> ((7 - j) * 8)) & 0xffu);
    for (int j = 0; j < 8; j++) buf[120 + j] = (uint8_t)((bit_lo >> ((7 - j) * 8)) & 0xffu);
    sha512_block(st, buf);
    for (int i = 0; i < 8; i++) {
        for (int j = 0; j < 8; j++) {
            out[i * 8 + j] = (uint8_t)((st[i] >> ((7 - j) * 8)) & 0xffu);
        }
    }
}

/* ============================================================================
 * 5. Pure-C AES-128/192/256 (FIPS 197) + CBC + GCM (NIST SP 800-38D)
 * ============================================================================ */

static const uint8_t S_AES_SBOX[256] = {
    0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
    0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
    0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
    0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
    0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
    0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
    0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
    0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
    0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
    0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
    0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
    0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
    0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
    0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
    0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
    0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16
};

static const uint8_t S_AES_RSBOX[256] = {
    0x52,0x09,0x6a,0xd5,0x30,0x36,0xa5,0x38,0xbf,0x40,0xa3,0x9e,0x81,0xf3,0xd7,0xfb,
    0x7c,0xe3,0x39,0x82,0x9b,0x2f,0xff,0x87,0x34,0x8e,0x43,0x44,0xc4,0xde,0xe9,0xcb,
    0x54,0x7b,0x94,0x32,0xa6,0xc2,0x23,0x3d,0xee,0x4c,0x95,0x0b,0x42,0xfa,0xc3,0x4e,
    0x08,0x2e,0xa1,0x66,0x28,0xd9,0x24,0xb2,0x76,0x5b,0xa2,0x49,0x6d,0x8b,0xd1,0x25,
    0x72,0xf8,0xf6,0x64,0x86,0x68,0x98,0x16,0xd4,0xa4,0x5c,0xcc,0x5d,0x65,0xb6,0x92,
    0x6c,0x70,0x48,0x50,0xfd,0xed,0xb9,0xda,0x5e,0x15,0x46,0x57,0xa7,0x8d,0x9d,0x84,
    0x90,0xd8,0xab,0x00,0x8c,0xbc,0xd3,0x0a,0xf7,0xe4,0x58,0x05,0xb8,0xb3,0x45,0x06,
    0xd0,0x2c,0x1e,0x8f,0xca,0x3f,0x0f,0x02,0xc1,0xaf,0xbd,0x03,0x01,0x13,0x8a,0x6b,
    0x3a,0x91,0x11,0x41,0x4f,0x67,0xdc,0xea,0x97,0xf2,0xcf,0xce,0xf0,0xb4,0xe6,0x73,
    0x96,0xac,0x74,0x22,0xe7,0xad,0x35,0x85,0xe2,0xf9,0x37,0xe8,0x1c,0x75,0xdf,0x6e,
    0x47,0xf1,0x1a,0x71,0x1d,0x29,0xc5,0x89,0x6f,0xb7,0x62,0x0e,0xaa,0x18,0xbe,0x1b,
    0xfc,0x56,0x3e,0x4b,0xc6,0xd2,0x79,0x20,0x9a,0xdb,0xc0,0xfe,0x78,0xcd,0x5a,0xf4,
    0x1f,0xdd,0xa8,0x33,0x88,0x07,0xc7,0x31,0xb1,0x12,0x10,0x59,0x27,0x80,0xec,0x5f,
    0x60,0x51,0x7f,0xa9,0x19,0xb5,0x4a,0x0d,0x2d,0xe5,0x7a,0x9f,0x93,0xc9,0x9c,0xef,
    0xa0,0xe0,0x3b,0x4d,0xae,0x2a,0xf5,0xb0,0xc8,0xeb,0xbb,0x3c,0x83,0x53,0x99,0x61,
    0x17,0x2b,0x04,0x7e,0xba,0x77,0xd6,0x26,0xe1,0x69,0x14,0x63,0x55,0x21,0x0c,0x7d
};

static const uint8_t S_AES_RCON[11] = {
    0x00,0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1b,0x36
};

typedef struct {
    uint8_t rk[240];
    int nr;
} simer_aes_ctx;

static inline uint8_t gf_xtime(uint8_t x) {
    return (uint8_t)((x << 1) ^ (((x >> 7) & 1u) * 0x1bu));
}

static inline uint8_t gf_mul(uint8_t a, uint8_t b) {
    uint8_t r = 0;
    for (int i = 0; i < 8; i++) {
        if (b & 1u) r ^= a;
        a = gf_xtime(a);
        b >>= 1;
    }
    return r;
}

static int simer_aes_init(simer_aes_ctx *ctx, const uint8_t *key, size_t key_len) {
    int nk;
    if (key_len == 16)      { nk = 4; ctx->nr = 10; }
    else if (key_len == 24) { nk = 6; ctx->nr = 12; }
    else if (key_len == 32) { nk = 8; ctx->nr = 14; }
    else return -1;

    memcpy(ctx->rk, key, key_len);
    int total_words = 4 * (ctx->nr + 1);
    for (int i = nk; i < total_words; i++) {
        uint8_t tmp[4];
        memcpy(tmp, ctx->rk + (i - 1) * 4, 4);
        if (i % nk == 0) {
            uint8_t t = tmp[0];
            tmp[0] = S_AES_SBOX[tmp[1]] ^ S_AES_RCON[i / nk];
            tmp[1] = S_AES_SBOX[tmp[2]];
            tmp[2] = S_AES_SBOX[tmp[3]];
            tmp[3] = S_AES_SBOX[t];
        } else if (nk > 6 && (i % nk) == 4) {
            tmp[0] = S_AES_SBOX[tmp[0]];
            tmp[1] = S_AES_SBOX[tmp[1]];
            tmp[2] = S_AES_SBOX[tmp[2]];
            tmp[3] = S_AES_SBOX[tmp[3]];
        }
        for (int j = 0; j < 4; j++) {
            ctx->rk[i * 4 + j] = ctx->rk[(i - nk) * 4 + j] ^ tmp[j];
        }
    }
    return 0;
}

static void simer_aes_encrypt_block(const simer_aes_ctx *ctx, const uint8_t in[16], uint8_t out[16]) {
    uint8_t s[16];
    for (int i = 0; i < 16; i++) s[i] = in[i] ^ ctx->rk[i];

    for (int r = 1; r <= ctx->nr; r++) {
        uint8_t t[16];
        for (int i = 0; i < 16; i++) s[i] = S_AES_SBOX[s[i]];
        t[0]  = s[0];  t[1]  = s[5];  t[2]  = s[10]; t[3]  = s[15];
        t[4]  = s[4];  t[5]  = s[9];  t[6]  = s[14]; t[7]  = s[3];
        t[8]  = s[8];  t[9]  = s[13]; t[10] = s[2];  t[11] = s[7];
        t[12] = s[12]; t[13] = s[1];  t[14] = s[6];  t[15] = s[11];
        if (r < ctx->nr) {
            for (int c = 0; c < 4; c++) {
                uint8_t a0 = t[c * 4], a1 = t[c * 4 + 1], a2 = t[c * 4 + 2], a3 = t[c * 4 + 3];
                uint8_t x = a0 ^ a1 ^ a2 ^ a3;
                s[c * 4 + 0] = a0 ^ x ^ gf_xtime(a0 ^ a1);
                s[c * 4 + 1] = a1 ^ x ^ gf_xtime(a1 ^ a2);
                s[c * 4 + 2] = a2 ^ x ^ gf_xtime(a2 ^ a3);
                s[c * 4 + 3] = a3 ^ x ^ gf_xtime(a3 ^ a0);
            }
        } else {
            memcpy(s, t, 16);
        }
        const uint8_t *rk = ctx->rk + r * 16;
        for (int i = 0; i < 16; i++) s[i] ^= rk[i];
    }
    memcpy(out, s, 16);
}

static void simer_aes_decrypt_block(const simer_aes_ctx *ctx, const uint8_t in[16], uint8_t out[16]) {
    uint8_t s[16];
    const uint8_t *rk = ctx->rk + ctx->nr * 16;
    for (int i = 0; i < 16; i++) s[i] = in[i] ^ rk[i];

    for (int r = ctx->nr - 1; r >= 0; r--) {
        uint8_t t[16];
        t[0]  = s[0];  t[1]  = s[13]; t[2]  = s[10]; t[3]  = s[7];
        t[4]  = s[4];  t[5]  = s[1];  t[6]  = s[14]; t[7]  = s[11];
        t[8]  = s[8];  t[9]  = s[5];  t[10] = s[2];  t[11] = s[15];
        t[12] = s[12]; t[13] = s[9];  t[14] = s[6];  t[15] = s[3];
        for (int i = 0; i < 16; i++) t[i] = S_AES_RSBOX[t[i]];

        rk = ctx->rk + r * 16;
        for (int i = 0; i < 16; i++) t[i] ^= rk[i];

        if (r > 0) {
            for (int c = 0; c < 4; c++) {
                uint8_t a0 = t[c * 4], a1 = t[c * 4 + 1], a2 = t[c * 4 + 2], a3 = t[c * 4 + 3];
                s[c * 4 + 0] = gf_mul(a0, 0x0e) ^ gf_mul(a1, 0x0b) ^ gf_mul(a2, 0x0d) ^ gf_mul(a3, 0x09);
                s[c * 4 + 1] = gf_mul(a0, 0x09) ^ gf_mul(a1, 0x0e) ^ gf_mul(a2, 0x0b) ^ gf_mul(a3, 0x0d);
                s[c * 4 + 2] = gf_mul(a0, 0x0d) ^ gf_mul(a1, 0x09) ^ gf_mul(a2, 0x0e) ^ gf_mul(a3, 0x0b);
                s[c * 4 + 3] = gf_mul(a0, 0x0b) ^ gf_mul(a1, 0x0d) ^ gf_mul(a2, 0x09) ^ gf_mul(a3, 0x0e);
            }
        } else {
            memcpy(s, t, 16);
        }
    }
    memcpy(out, s, 16);
}

static void ghash_mul(uint8_t x[16], const uint8_t h[16]) {
    uint8_t z[16] = {0};
    uint8_t v[16];
    memcpy(v, h, 16);
    for (int i = 0; i < 16; i++) {
        for (int b = 7; b >= 0; b--) {
            if ((x[i] >> b) & 1u) {
                for (int k = 0; k < 16; k++) z[k] ^= v[k];
            }
            uint8_t lsb = v[15] & 1u;
            for (int k = 15; k > 0; k--) {
                v[k] = (uint8_t)((v[k] >> 1) | ((v[k - 1] & 1u) << 7));
            }
            v[0] >>= 1;
            if (lsb) v[0] ^= 0xe1u;
        }
    }
    memcpy(x, z, 16);
}

static void ghash_update(uint8_t y[16], const uint8_t h[16], const uint8_t *data, size_t len) {
    size_t pos = 0;
    while (pos < len) {
        size_t n = (len - pos >= 16) ? 16 : (len - pos);
        for (size_t i = 0; i < n; i++) y[i] ^= data[pos + i];
        ghash_mul(y, h);
        pos += n;
    }
}

static void gcm_inc32(uint8_t ctr[16]) {
    uint32_t v = ((uint32_t)ctr[12] << 24)
               | ((uint32_t)ctr[13] << 16)
               | ((uint32_t)ctr[14] << 8)
               | ((uint32_t)ctr[15]);
    v++;
    ctr[12] = (uint8_t)((v >> 24) & 0xffu);
    ctr[13] = (uint8_t)((v >> 16) & 0xffu);
    ctr[14] = (uint8_t)((v >> 8) & 0xffu);
    ctr[15] = (uint8_t)(v & 0xffu);
}

static void wr64be(uint8_t *p, uint64_t v) {
    for (int i = 0; i < 8; i++) p[i] = (uint8_t)((v >> ((7 - i) * 8)) & 0xffu);
}

/* ============================================================================
 * 6. Exported CNG-Compatible Crypto FFI Functions
 * ============================================================================ */

SIMER_EXPORT int32_t simer_cng_random(uint8_t *out, size_t len) {
    if (len == 0) return 0;
    if (!out) return -1;
    return simer_random_bytes(out, len);
}

SIMER_EXPORT int32_t simer_cng_hash(int32_t alg, const uint8_t *data, size_t dlen,
                                    uint8_t *out_buf, size_t *out_len) {
    if (!out_buf || !out_len) return -1;
    const uint8_t empty = 0;
    const uint8_t *src = (data && dlen > 0) ? data : &empty;
    switch (alg) {
        case 1:
            if (*out_len < 16) return -2;
            simer_md5(src, dlen, out_buf);
            *out_len = 16;
            return 0;
        case 2:
            if (*out_len < 20) return -2;
            simer_sha1(src, dlen, out_buf);
            *out_len = 20;
            return 0;
        case 3:
            if (*out_len < 32) return -2;
            simer_sha256(src, dlen, out_buf);
            *out_len = 32;
            return 0;
        case 4:
            if (*out_len < 64) return -2;
            simer_sha512(src, dlen, out_buf);
            *out_len = 64;
            return 0;
        default:
            return -3;
    }
}

SIMER_EXPORT int32_t simer_cng_hmac(int32_t alg, const uint8_t *key, size_t klen,
                                    const uint8_t *data, size_t dlen,
                                    uint8_t *out_buf, size_t *out_len) {
    if (!out_buf || !out_len) return -1;
    size_t block_size = 64;
    size_t digest_size = 32;
    switch (alg) {
        case 1: block_size = 64;  digest_size = 16; break;
        case 2: block_size = 64;  digest_size = 20; break;
        case 3: block_size = 64;  digest_size = 32; break;
        case 4: block_size = 128; digest_size = 64; break;
        default: return -3;
    }
    if (*out_len < digest_size) return -2;

    if (alg == 3) {
        const uint8_t empty = 0;
        simer_hmac_sha256(key ? key : &empty, klen, (data && dlen > 0) ? data : &empty, dlen, out_buf);
        *out_len = 32;
        return 0;
    }

    uint8_t kblock[128];
    memset(kblock, 0, sizeof(kblock));
    if (key && klen > block_size) {
        size_t tmp_len = digest_size;
        if (simer_cng_hash(alg, key, klen, kblock, &tmp_len) != 0) return -4;
    } else if (key && klen > 0) {
        memcpy(kblock, key, klen);
    }

    uint8_t *inner_in = (uint8_t *)malloc(block_size + dlen);
    if (!inner_in) { s_secure_zero(kblock, sizeof(kblock)); return -5; }
    for (size_t i = 0; i < block_size; i++) inner_in[i] = kblock[i] ^ 0x36u;
    if (data && dlen > 0) memcpy(inner_in + block_size, data, dlen);

    uint8_t inner_hash[64];
    size_t ih_len = sizeof(inner_hash);
    int rc = simer_cng_hash(alg, inner_in, block_size + dlen, inner_hash, &ih_len);
    s_secure_zero(inner_in, block_size + dlen);
    free(inner_in);
    if (rc != 0) { s_secure_zero(kblock, sizeof(kblock)); return -6; }

    uint8_t outer_in[128 + 64];
    for (size_t i = 0; i < block_size; i++) outer_in[i] = kblock[i] ^ 0x5cu;
    memcpy(outer_in + block_size, inner_hash, digest_size);
    size_t oh_len = digest_size;
    rc = simer_cng_hash(alg, outer_in, block_size + digest_size, out_buf, &oh_len);

    s_secure_zero(kblock, sizeof(kblock));
    s_secure_zero(inner_hash, sizeof(inner_hash));
    s_secure_zero(outer_in, sizeof(outer_in));
    if (rc != 0) return -7;
    *out_len = digest_size;
    return 0;
}

SIMER_EXPORT int32_t simer_cng_aes_cbc(int32_t enc, const uint8_t *key, size_t klen,
                                       const uint8_t *iv16, const uint8_t *in_buf, size_t in_len,
                                       uint8_t *out_buf, size_t *out_len) {
    if (!key || !iv16 || !out_len) return -1;
    if ((in_len % 16) != 0 || *out_len < in_len) return -2;
    if (in_len == 0) { *out_len = 0; return 0; }
    if (!in_buf || !out_buf) return -3;

    simer_aes_ctx ctx;
    if (simer_aes_init(&ctx, key, klen) != 0) return -4;

    uint8_t iv[16];
    memcpy(iv, iv16, 16);

    if (enc) {
        uint8_t blk[16];
        for (size_t pos = 0; pos < in_len; pos += 16) {
            for (int i = 0; i < 16; i++) blk[i] = in_buf[pos + i] ^ iv[i];
            simer_aes_encrypt_block(&ctx, blk, out_buf + pos);
            memcpy(iv, out_buf + pos, 16);
        }
        s_secure_zero(blk, sizeof(blk));
    } else {
        uint8_t dec[16], next_iv[16];
        for (size_t pos = 0; pos < in_len; pos += 16) {
            memcpy(next_iv, in_buf + pos, 16);
            simer_aes_decrypt_block(&ctx, next_iv, dec);
            for (int i = 0; i < 16; i++) out_buf[pos + i] = dec[i] ^ iv[i];
            memcpy(iv, next_iv, 16);
        }
        s_secure_zero(dec, sizeof(dec));
        s_secure_zero(next_iv, sizeof(next_iv));
    }

    s_secure_zero(&ctx, sizeof(ctx));
    s_secure_zero(iv, sizeof(iv));
    *out_len = in_len;
    return 0;
}

SIMER_EXPORT int32_t simer_cng_aes_gcm(int32_t enc, const uint8_t *key, size_t klen,
                                       const uint8_t *nonce12, const uint8_t *aad, size_t aad_len,
                                       const uint8_t *in_buf, size_t in_len,
                                       uint8_t *tag16, uint8_t *out_buf) {
    if (!key || !nonce12 || !tag16) return -1;
    if (in_len > 0 && (!in_buf || !out_buf)) return -2;

    simer_aes_ctx ctx;
    if (simer_aes_init(&ctx, key, klen) != 0) return -3;

    uint8_t zeros[16] = {0};
    uint8_t h[16];
    simer_aes_encrypt_block(&ctx, zeros, h);

    uint8_t j0[16];
    memcpy(j0, nonce12, 12);
    j0[12] = 0; j0[13] = 0; j0[14] = 0; j0[15] = 1;

    uint8_t s0[16];
    simer_aes_encrypt_block(&ctx, j0, s0);

    uint8_t ctr[16];
    memcpy(ctr, j0, 16);

    if (enc) {
        uint8_t ks[16];
        for (size_t pos = 0; pos < in_len; pos += 16) {
            gcm_inc32(ctr);
            simer_aes_encrypt_block(&ctx, ctr, ks);
            size_t n = (in_len - pos >= 16) ? 16 : (in_len - pos);
            for (size_t i = 0; i < n; i++) out_buf[pos + i] = in_buf[pos + i] ^ ks[i];
        }
        s_secure_zero(ks, sizeof(ks));

        uint8_t y[16] = {0};
        if (aad && aad_len > 0) ghash_update(y, h, aad, aad_len);
        if (in_len > 0) ghash_update(y, h, out_buf, in_len);
        uint8_t lens[16];
        wr64be(lens, (uint64_t)aad_len * 8ULL);
        wr64be(lens + 8, (uint64_t)in_len * 8ULL);
        ghash_update(y, h, lens, 16);

        for (int i = 0; i < 16; i++) tag16[i] = y[i] ^ s0[i];
        s_secure_zero(&ctx, sizeof(ctx));
        s_secure_zero(h, sizeof(h));
        s_secure_zero(s0, sizeof(s0));
        return 0;
    } else {
        uint8_t y[16] = {0};
        if (aad && aad_len > 0) ghash_update(y, h, aad, aad_len);
        if (in_len > 0) ghash_update(y, h, in_buf, in_len);
        uint8_t lens[16];
        wr64be(lens, (uint64_t)aad_len * 8ULL);
        wr64be(lens + 8, (uint64_t)in_len * 8ULL);
        ghash_update(y, h, lens, 16);

        uint8_t calc_tag[16];
        for (int i = 0; i < 16; i++) calc_tag[i] = y[i] ^ s0[i];
        int ok = s_ct_memeq(calc_tag, tag16, 16);
        s_secure_zero(calc_tag, sizeof(calc_tag));
        if (!ok) {
            s_secure_zero(&ctx, sizeof(ctx));
            s_secure_zero(h, sizeof(h));
            s_secure_zero(s0, sizeof(s0));
            return -4;
        }

        uint8_t ks[16];
        for (size_t pos = 0; pos < in_len; pos += 16) {
            gcm_inc32(ctr);
            simer_aes_encrypt_block(&ctx, ctr, ks);
            size_t n = (in_len - pos >= 16) ? 16 : (in_len - pos);
            for (size_t i = 0; i < n; i++) out_buf[pos + i] = in_buf[pos + i] ^ ks[i];
        }
        s_secure_zero(ks, sizeof(ks));
        s_secure_zero(&ctx, sizeof(ctx));
        s_secure_zero(h, sizeof(h));
        s_secure_zero(s0, sizeof(s0));
        return 0;
    }
}

/* ============================================================================
 * 7. Exported Cloud Resilience Shield FFI Functions
 * ============================================================================ */

SIMER_EXPORT char *simer_shield_endpoints(void) {
#ifndef SIMER_KEYS_GENERATED
    char *empty = (char *)malloc(1);
    if (empty) empty[0] = '\0';
    return empty;
#else
    char *out = (char *)malloc(SIMER_ENDPOINTS_LEN + 1);
    if (!out) return NULL;
    for (size_t i = 0; i < SIMER_ENDPOINTS_LEN; i++) {
        out[i] = (char)(SIMER_EP_MASKED[i] ^ SIMER_EP_MASK[i]);
    }
    out[SIMER_ENDPOINTS_LEN] = '\0';
    return out;
#endif
}

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static size_t decode_hex_bytes(const char *hex, uint8_t *out, size_t max_len) {
    if (!hex || !out) return 0;
    size_t len = strlen(hex);
    if ((len & 1u) != 0 || (len / 2u) > max_len) return 0;
    for (size_t i = 0; i < len / 2u; i++) {
        int hi = hex_nibble(hex[i * 2u]);
        int lo = hex_nibble(hex[i * 2u + 1u]);
        if (hi < 0 || lo < 0) return 0;
        out[i] = (uint8_t)((hi << 4) | lo);
    }
    return len / 2u;
}

static uint8_t *open_smr1_nul(const uint8_t key[32], const char *aad_str,
                              const uint8_t *blob, size_t blob_len, size_t *out_len) {
    if (out_len) *out_len = 0;
    uint8_t *plain = NULL;
    size_t plen = 0;
    int rc = simer_aead_decrypt(key, (const uint8_t *)aad_str, aad_str ? strlen(aad_str) : 0,
                                blob, blob_len, &plain, &plen);
    if (rc != 0 || !plain) return NULL;
    uint8_t *res = (uint8_t *)realloc(plain, plen + 1);
    if (!res) {
        s_secure_zero(plain, plen);
        free(plain);
        return NULL;
    }
    res[plen] = '\0';
    if (out_len) *out_len = plen;
    return res;
}

SIMER_EXPORT char *simer_shield_sign_request(const char *plmn, const char *ts,
                                             const char *nonce, const char *did) {
    if (!plmn || !ts || !nonce || !did) return NULL;
    uint8_t api_key[64];
    size_t klen = 0;
    if (reconstruct_master_key(api_key, &klen) != 0 || klen != 32) return NULL;

    size_t msg_cap = strlen(plmn) + strlen(ts) + strlen(nonce) + strlen(did) + 24;
    char *msg = (char *)malloc(msg_cap);
    if (!msg) { s_secure_zero(api_key, sizeof(api_key)); return NULL; }
    int n = snprintf(msg, msg_cap, "simer-v1|%s|%s|%s|%s", plmn, ts, nonce, did);
    if (n <= 0) {
        free(msg);
        s_secure_zero(api_key, sizeof(api_key));
        return NULL;
    }

    uint8_t mac[32];
    simer_hmac_sha256(api_key, 32, (const uint8_t *)msg, (size_t)n, mac);
    s_secure_zero(api_key, sizeof(api_key));
    free(msg);

    char *hex_out = (char *)malloc(65);
    if (!hex_out) { s_secure_zero(mac, sizeof(mac)); return NULL; }
    bytes_to_hex_lower(mac, 32, hex_out);
    s_secure_zero(mac, sizeof(mac));
    return hex_out;
}

SIMER_EXPORT uint8_t *simer_shield_open_preset(const char *plmn, const char *nonce,
                                               const uint8_t *blob, size_t blob_len,
                                               size_t *out_len) {
    if (!plmn || !nonce || !blob || !out_len) return NULL;
    uint8_t nonce_bytes[16];
    if (decode_hex_bytes(nonce, nonce_bytes, sizeof(nonce_bytes)) != 16) return NULL;

    uint8_t api_key[64];
    size_t klen = 0;
    if (reconstruct_master_key(api_key, &klen) != 0 || klen != 32) return NULL;

    uint8_t kmat[32 + 4 + 16];
    memcpy(kmat, api_key, 32);
    memcpy(kmat + 32, "resp", 4);
    memcpy(kmat + 36, nonce_bytes, 16);
    s_secure_zero(api_key, sizeof(api_key));

    uint8_t resp_key[32];
    simer_sha256(kmat, sizeof(kmat), resp_key);
    s_secure_zero(kmat, sizeof(kmat));

    char aad[64];
    snprintf(aad, sizeof(aad), "vp:%s", plmn);
    uint8_t *res = open_smr1_nul(resp_key, aad, blob, blob_len, out_len);
    s_secure_zero(resp_key, sizeof(resp_key));
    return res;
}

SIMER_EXPORT uint8_t *simer_shield_open_offline_pack(const uint8_t *blob, size_t blob_len,
                                                     size_t *out_len) {
    if (!blob || !out_len) return NULL;
    uint8_t api_key[64];
    size_t klen = 0;
    if (reconstruct_master_key(api_key, &klen) != 0 || klen != 32) return NULL;

    uint8_t kmat[32 + 12];
    memcpy(kmat, api_key, 32);
    memcpy(kmat + 32, "offline_pack", 12);
    s_secure_zero(api_key, sizeof(api_key));

    uint8_t pack_key[32];
    simer_sha256(kmat, sizeof(kmat), pack_key);
    s_secure_zero(kmat, sizeof(kmat));

    uint8_t *res = open_smr1_nul(pack_key, "pack:v1", blob, blob_len, out_len);
    s_secure_zero(pack_key, sizeof(pack_key));
    return res;
}

SIMER_EXPORT uint8_t *simer_shield_seal_cache(const char *plmn, const uint8_t *data,
                                              size_t data_len, size_t *out_len) {
    if (!plmn || !data || !out_len) return NULL;
    uint8_t api_key[64];
    size_t klen = 0;
    if (reconstruct_master_key(api_key, &klen) != 0 || klen != 32) return NULL;

    uint8_t kmat[32 + 16];
    memcpy(kmat, api_key, 32);
    memcpy(kmat + 32, "android-cache-v1", 16);
    s_secure_zero(api_key, sizeof(api_key));

    uint8_t cache_key[32];
    simer_sha256(kmat, sizeof(kmat), cache_key);
    s_secure_zero(kmat, sizeof(kmat));

    uint8_t nonce[12];
    if (simer_random_bytes(nonce, sizeof(nonce)) != 0) {
        s_secure_zero(cache_key, sizeof(cache_key));
        return NULL;
    }

    char aad[64];
    snprintf(aad, sizeof(aad), "androidcache:%s", plmn);

    uint8_t *blob = NULL;
    size_t blen = 0;
    int rc = simer_aead_encrypt(cache_key, nonce, (const uint8_t *)aad, strlen(aad), data, data_len, &blob, &blen);
    s_secure_zero(cache_key, sizeof(cache_key));
    s_secure_zero(nonce, sizeof(nonce));
    if (rc != 0) return NULL;
    *out_len = blen;
    return blob;
}

SIMER_EXPORT uint8_t *simer_shield_open_cache(const char *plmn, const uint8_t *blob,
                                              size_t blob_len, size_t *out_len) {
    if (!plmn || !blob || !out_len) return NULL;
    uint8_t api_key[64];
    size_t klen = 0;
    if (reconstruct_master_key(api_key, &klen) != 0 || klen != 32) return NULL;

    uint8_t kmat[32 + 16];
    memcpy(kmat, api_key, 32);
    memcpy(kmat + 32, "android-cache-v1", 16);
    s_secure_zero(api_key, sizeof(api_key));

    uint8_t cache_key[32];
    simer_sha256(kmat, sizeof(kmat), cache_key);
    s_secure_zero(kmat, sizeof(kmat));

    char aad[64];
    snprintf(aad, sizeof(aad), "androidcache:%s", plmn);
    uint8_t *res = open_smr1_nul(cache_key, aad, blob, blob_len, out_len);
    s_secure_zero(cache_key, sizeof(cache_key));
    return res;
}
