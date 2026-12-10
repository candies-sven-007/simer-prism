#ifndef SIMER_SHIELD_CRYPTO_H
#define SIMER_SHIELD_CRYPTO_H

#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#ifdef __ANDROID__
#include <zlib.h>
#endif

/* ============================================================================
 * 1. FIPS 180-4 SHA-256
 * ============================================================================ */
typedef struct {
    uint32_t state[8];
    uint64_t bitlen;
    uint8_t data[64];
    size_t datalen;
} simer_sha256_ctx;

static inline uint32_t s_rotr32(uint32_t x, uint32_t n) {
    return (x >> n) | (x << (32 - n));
}

static inline uint32_t s_rotl32(uint32_t x, uint32_t n) {
    return (x << n) | (x >> (32 - n));
}

static inline uint16_t s_rd16le(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static inline uint32_t s_rd32le(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8)
         | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline uint64_t s_rd64le(const uint8_t *p) {
    return (uint64_t)s_rd32le(p) | ((uint64_t)s_rd32le(p + 4) << 32);
}

static inline void s_wr32le(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xff);
    p[1] = (uint8_t)((v >> 8) & 0xff);
    p[2] = (uint8_t)((v >> 16) & 0xff);
    p[3] = (uint8_t)((v >> 24) & 0xff);
}

static inline void s_wr64le(uint8_t *p, uint64_t v) {
    s_wr32le(p, (uint32_t)(v & 0xffffffffULL));
    s_wr32le(p + 4, (uint32_t)(v >> 32));
}

static void s_secure_zero(void *ptr, size_t len) {
    volatile uint8_t *p = (volatile uint8_t *)ptr;
    while (len--) *p++ = 0;
}

static int s_ct_memeq(const uint8_t *a, const uint8_t *b, size_t len) {
    uint8_t diff = 0;
    for (size_t i = 0; i < len; i++) diff |= (uint8_t)(a[i] ^ b[i]);
    return diff == 0;
}

static const uint32_t S_SHA256_K[64] = {
    0x428a2f98u,0x71374491u,0xb5c0fbcfu,0xe9b5dba5u,0x3956c25bu,0x59f111f1u,0x923f82a4u,0xab1c5ed5u,
    0xd807aa98u,0x12835b01u,0x243185beu,0x550c7dc3u,0x72be5d74u,0x80deb1feu,0x9bdc06a7u,0xc19bf174u,
    0xe49b69c1u,0xefbe4786u,0x0fc19dc6u,0x240ca1ccu,0x2de92c6fu,0x4a7484aau,0x5cb0a9dcu,0x76f988dau,
    0x983e5152u,0xa831c66du,0xb00327c8u,0xbf597fc7u,0xc6e00bf3u,0xd5a79147u,0x06ca6351u,0x14292967u,
    0x27b70a85u,0x2e1b2138u,0x4d2c6dfcu,0x53380d13u,0x650a7354u,0x766a0abbu,0x81c2c92eu,0x92722c85u,
    0xa2bfe8a1u,0xa81a664bu,0xc24b8b70u,0xc76c51a3u,0xd192e819u,0xd6990624u,0xf40e3585u,0x106aa070u,
    0x19a4c116u,0x1e376c08u,0x2748774cu,0x34b0bcb5u,0x391c0cb3u,0x4ed8aa4au,0x5b9cca4fu,0x682e6ff3u,
    0x748f82eeu,0x78a5636fu,0x84c87814u,0x8cc70208u,0x90befffau,0xa4506cebu,0xbef9a3f7u,0xc67178f2u
};

static void simer_sha256_transform(simer_sha256_ctx *ctx, const uint8_t data[64]) {
    uint32_t m[64];
    for (int i = 0; i < 16; i++) {
        m[i] = ((uint32_t)data[i * 4] << 24)
             | ((uint32_t)data[i * 4 + 1] << 16)
             | ((uint32_t)data[i * 4 + 2] << 8)
             | ((uint32_t)data[i * 4 + 3]);
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = s_rotr32(m[i - 15], 7) ^ s_rotr32(m[i - 15], 18) ^ (m[i - 15] >> 3);
        uint32_t s1 = s_rotr32(m[i - 2], 17) ^ s_rotr32(m[i - 2], 19) ^ (m[i - 2] >> 10);
        m[i] = m[i - 16] + s0 + m[i - 7] + s1;
    }
    uint32_t a = ctx->state[0], b = ctx->state[1], c = ctx->state[2], d = ctx->state[3];
    uint32_t e = ctx->state[4], f = ctx->state[5], g = ctx->state[6], h = ctx->state[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = s_rotr32(e, 6) ^ s_rotr32(e, 11) ^ s_rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = h + S1 + ch + S_SHA256_K[i] + m[i];
        uint32_t S0 = s_rotr32(a, 2) ^ s_rotr32(a, 13) ^ s_rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    ctx->state[0] += a; ctx->state[1] += b; ctx->state[2] += c; ctx->state[3] += d;
    ctx->state[4] += e; ctx->state[5] += f; ctx->state[6] += g; ctx->state[7] += h;
}

static void simer_sha256_init(simer_sha256_ctx *ctx) {
    ctx->datalen = 0;
    ctx->bitlen = 0;
    ctx->state[0] = 0x6a09e667u; ctx->state[1] = 0xbb67ae85u;
    ctx->state[2] = 0x3c6ef372u; ctx->state[3] = 0xa54ff53au;
    ctx->state[4] = 0x510e527fu; ctx->state[5] = 0x9b05688cu;
    ctx->state[6] = 0x1f83d9abu; ctx->state[7] = 0x5be0cd19u;
}

static void simer_sha256_update(simer_sha256_ctx *ctx, const uint8_t *data, size_t len) {
    for (size_t i = 0; i < len; i++) {
        ctx->data[ctx->datalen++] = data[i];
        if (ctx->datalen == 64) {
            simer_sha256_transform(ctx, ctx->data);
            ctx->bitlen += 512;
            ctx->datalen = 0;
        }
    }
}

static void simer_sha256_final(simer_sha256_ctx *ctx, uint8_t hash[32]) {
    size_t i = ctx->datalen;
    ctx->bitlen += (uint64_t)ctx->datalen * 8ULL;
    ctx->data[i++] = 0x80;
    if (i > 56) {
        while (i < 64) ctx->data[i++] = 0;
        simer_sha256_transform(ctx, ctx->data);
        i = 0;
    }
    while (i < 56) ctx->data[i++] = 0;
    for (int j = 0; j < 8; j++) {
        ctx->data[56 + j] = (uint8_t)((ctx->bitlen >> ((7 - j) * 8)) & 0xff);
    }
    simer_sha256_transform(ctx, ctx->data);
    for (int j = 0; j < 8; j++) {
        hash[j * 4]     = (uint8_t)((ctx->state[j] >> 24) & 0xff);
        hash[j * 4 + 1] = (uint8_t)((ctx->state[j] >> 16) & 0xff);
        hash[j * 4 + 2] = (uint8_t)((ctx->state[j] >> 8) & 0xff);
        hash[j * 4 + 3] = (uint8_t)(ctx->state[j] & 0xff);
    }
}

static void simer_sha256(const uint8_t *data, size_t len, uint8_t out[32]) {
    simer_sha256_ctx ctx;
    simer_sha256_init(&ctx);
    simer_sha256_update(&ctx, data, len);
    simer_sha256_final(&ctx, out);
}

static void simer_hmac_sha256(const uint8_t *key, size_t key_len,
                              const uint8_t *msg, size_t msg_len,
                              uint8_t out[32]) {
    uint8_t kblock[64];
    memset(kblock, 0, sizeof(kblock));
    if (key_len > 64) {
        simer_sha256(key, key_len, kblock);
    } else {
        memcpy(kblock, key, key_len);
    }
    uint8_t ipad[64], opad[64];
    for (int i = 0; i < 64; i++) {
        ipad[i] = kblock[i] ^ 0x36u;
        opad[i] = kblock[i] ^ 0x5cu;
    }
    simer_sha256_ctx ctx;
    uint8_t inner[32];
    simer_sha256_init(&ctx);
    simer_sha256_update(&ctx, ipad, 64);
    simer_sha256_update(&ctx, msg, msg_len);
    simer_sha256_final(&ctx, inner);

    simer_sha256_init(&ctx);
    simer_sha256_update(&ctx, opad, 64);
    simer_sha256_update(&ctx, inner, 32);
    simer_sha256_final(&ctx, out);

    s_secure_zero(kblock, sizeof(kblock));
    s_secure_zero(ipad, sizeof(ipad));
    s_secure_zero(opad, sizeof(opad));
    s_secure_zero(inner, sizeof(inner));
}

static int simer_random_bytes(uint8_t *out, size_t len) {
    FILE *fp = fopen("/dev/urandom", "rb");
    if (!fp) return -1;
    size_t got = fread(out, 1, len, fp);
    fclose(fp);
    return (got == len) ? 0 : -2;
}

/* ============================================================================
 * 2. RFC 8439 ChaCha20-Poly1305 AEAD
 * ============================================================================ */
#define S_QR(a, b, c, d) do { \
    a += b; d ^= a; d = s_rotl32(d, 16); \
    c += d; b ^= c; b = s_rotl32(b, 12); \
    a += b; d ^= a; d = s_rotl32(d, 8);  \
    c += d; b ^= c; b = s_rotl32(b, 7);  \
} while (0)

static void simer_chacha20_block(const uint8_t key[32], uint32_t counter,
                                 const uint8_t nonce[12], uint8_t out[64]) {
    uint32_t st[16], x[16];
    st[0] = 0x61707865u; st[1] = 0x3320646eu;
    st[2] = 0x79622d32u; st[3] = 0x6b206574u;
    for (int i = 0; i < 8; i++) st[4 + i] = s_rd32le(key + i * 4);
    st[12] = counter;
    st[13] = s_rd32le(nonce);
    st[14] = s_rd32le(nonce + 4);
    st[15] = s_rd32le(nonce + 8);
    memcpy(x, st, sizeof(st));
    for (int i = 0; i < 10; i++) {
        S_QR(x[0], x[4], x[8],  x[12]);
        S_QR(x[1], x[5], x[9],  x[13]);
        S_QR(x[2], x[6], x[10], x[14]);
        S_QR(x[3], x[7], x[11], x[15]);
        S_QR(x[0], x[5], x[10], x[15]);
        S_QR(x[1], x[6], x[11], x[12]);
        S_QR(x[2], x[7], x[8],  x[13]);
        S_QR(x[3], x[4], x[9],  x[14]);
    }
    for (int i = 0; i < 16; i++) s_wr32le(out + i * 4, x[i] + st[i]);
}

static void simer_chacha20_xor(const uint8_t key[32], uint32_t counter,
                               const uint8_t nonce[12],
                               const uint8_t *in, uint8_t *out, size_t len) {
    uint8_t ks[64];
    size_t off = 0;
    while (off < len) {
        simer_chacha20_block(key, counter++, nonce, ks);
        size_t n = (len - off > 64) ? 64 : (len - off);
        for (size_t i = 0; i < n; i++) out[off + i] = in[off + i] ^ ks[i];
        off += n;
    }
    s_secure_zero(ks, sizeof(ks));
}

/* Poly1305 (Donna 26-bit limb implementation, RFC 8439 compliant) */
typedef struct {
    uint32_t r[5];
    uint32_t h[5];
    uint32_t pad[4];
    uint8_t buf[16];
    size_t leftover;
} simer_poly1305_ctx;

static void simer_poly1305_init(simer_poly1305_ctx *st, const uint8_t key[32]) {
    st->r[0] = (s_rd32le(key + 0)) & 0x3ffffffu;
    st->r[1] = (s_rd32le(key + 3) >> 2) & 0x3ffff03u;
    st->r[2] = (s_rd32le(key + 6) >> 4) & 0x3ffc0ffu;
    st->r[3] = (s_rd32le(key + 9) >> 6) & 0x3f03fffu;
    st->r[4] = (s_rd32le(key + 12) >> 8) & 0x00fffffu;
    st->h[0] = st->h[1] = st->h[2] = st->h[3] = st->h[4] = 0;
    st->pad[0] = s_rd32le(key + 16);
    st->pad[1] = s_rd32le(key + 20);
    st->pad[2] = s_rd32le(key + 24);
    st->pad[3] = s_rd32le(key + 28);
    st->leftover = 0;
}

static void simer_poly1305_blocks(simer_poly1305_ctx *st, const uint8_t *m, size_t bytes, int is_final) {
    uint32_t hibit = is_final ? 0u : (1u << 24);
    uint32_t r0 = st->r[0], r1 = st->r[1], r2 = st->r[2], r3 = st->r[3], r4 = st->r[4];
    uint32_t s1 = r1 * 5, s2 = r2 * 5, s3 = r3 * 5, s4 = r4 * 5;
    uint32_t h0 = st->h[0], h1 = st->h[1], h2 = st->h[2], h3 = st->h[3], h4 = st->h[4];
    while (bytes >= 16) {
        h0 += (s_rd32le(m + 0)) & 0x3ffffffu;
        h1 += (s_rd32le(m + 3) >> 2) & 0x3ffffffu;
        h2 += (s_rd32le(m + 6) >> 4) & 0x3ffffffu;
        h3 += (s_rd32le(m + 9) >> 6) & 0x3ffffffu;
        h4 += (s_rd32le(m + 12) >> 8) | hibit;

        uint64_t d0 = (uint64_t)h0 * r0 + (uint64_t)h1 * s4 + (uint64_t)h2 * s3 + (uint64_t)h3 * s2 + (uint64_t)h4 * s1;
        uint64_t d1 = (uint64_t)h0 * r1 + (uint64_t)h1 * r0 + (uint64_t)h2 * s4 + (uint64_t)h3 * s3 + (uint64_t)h4 * s2;
        uint64_t d2 = (uint64_t)h0 * r2 + (uint64_t)h1 * r1 + (uint64_t)h2 * r0 + (uint64_t)h3 * s4 + (uint64_t)h4 * s3;
        uint64_t d3 = (uint64_t)h0 * r3 + (uint64_t)h1 * r2 + (uint64_t)h2 * r1 + (uint64_t)h3 * r0 + (uint64_t)h4 * s4;
        uint64_t d4 = (uint64_t)h0 * r4 + (uint64_t)h1 * r3 + (uint64_t)h2 * r2 + (uint64_t)h3 * r1 + (uint64_t)h4 * r0;

        uint32_t c;
        c = (uint32_t)(d0 >> 26); h0 = (uint32_t)d0 & 0x3ffffffu; d1 += c;
        c = (uint32_t)(d1 >> 26); h1 = (uint32_t)d1 & 0x3ffffffu; d2 += c;
        c = (uint32_t)(d2 >> 26); h2 = (uint32_t)d2 & 0x3ffffffu; d3 += c;
        c = (uint32_t)(d3 >> 26); h3 = (uint32_t)d3 & 0x3ffffffu; d4 += c;
        c = (uint32_t)(d4 >> 26); h4 = (uint32_t)d4 & 0x3ffffffu; h0 += c * 5;
        c = h0 >> 26; h0 &= 0x3ffffffu; h1 += c;

        m += 16;
        bytes -= 16;
    }
    st->h[0] = h0; st->h[1] = h1; st->h[2] = h2; st->h[3] = h3; st->h[4] = h4;
}

static void simer_poly1305_update(simer_poly1305_ctx *st, const uint8_t *m, size_t bytes) {
    if (st->leftover) {
        size_t want = 16 - st->leftover;
        if (want > bytes) want = bytes;
        memcpy(st->buf + st->leftover, m, want);
        bytes -= want; m += want; st->leftover += want;
        if (st->leftover < 16) return;
        simer_poly1305_blocks(st, st->buf, 16, 0);
        st->leftover = 0;
    }
    if (bytes >= 16) {
        size_t want = bytes & ~(size_t)15;
        simer_poly1305_blocks(st, m, want, 0);
        m += want; bytes -= want;
    }
    if (bytes) {
        memcpy(st->buf, m, bytes);
        st->leftover = bytes;
    }
}

static void simer_poly1305_pad16(simer_poly1305_ctx *st, size_t len) {
    static const uint8_t zeros[16] = {0};
    size_t rem = len & 15;
    if (rem) simer_poly1305_update(st, zeros, 16 - rem);
}

static void simer_poly1305_final(simer_poly1305_ctx *st, uint8_t mac[16]) {
    if (st->leftover) {
        size_t i = st->leftover;
        st->buf[i++] = 1;
        while (i < 16) st->buf[i++] = 0;
        simer_poly1305_blocks(st, st->buf, 16, 1);
    }
    uint32_t h0 = st->h[0], h1 = st->h[1], h2 = st->h[2], h3 = st->h[3], h4 = st->h[4];
    uint32_t c;
    c = h1 >> 26; h1 &= 0x3ffffffu; h2 += c;
    c = h2 >> 26; h2 &= 0x3ffffffu; h3 += c;
    c = h3 >> 26; h3 &= 0x3ffffffu; h4 += c;
    c = h4 >> 26; h4 &= 0x3ffffffu; h0 += c * 5;
    c = h0 >> 26; h0 &= 0x3ffffffu; h1 += c;

    uint32_t g0 = h0 + 5; c = g0 >> 26; g0 &= 0x3ffffffu;
    uint32_t g1 = h1 + c; c = g1 >> 26; g1 &= 0x3ffffffu;
    uint32_t g2 = h2 + c; c = g2 >> 26; g2 &= 0x3ffffffu;
    uint32_t g3 = h3 + c; c = g3 >> 26; g3 &= 0x3ffffffu;
    uint32_t g4 = h4 + c - (1u << 26);

    uint32_t mask = (g4 >> 31) - 1u;
    g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask; g4 &= mask;
    mask = ~mask;
    h0 = (h0 & mask) | g0; h1 = (h1 & mask) | g1;
    h2 = (h2 & mask) | g2; h3 = (h3 & mask) | g3; h4 = (h4 & mask) | g4;

    h0 = (h0 | (h1 << 26)) & 0xffffffffu;
    h1 = ((h1 >> 6) | (h2 << 20)) & 0xffffffffu;
    h2 = ((h2 >> 12) | (h3 << 14)) & 0xffffffffu;
    h3 = ((h3 >> 18) | (h4 << 8)) & 0xffffffffu;

    uint64_t f;
    f = (uint64_t)h0 + st->pad[0];                h0 = (uint32_t)f;
    f = (uint64_t)h1 + st->pad[1] + (f >> 32);    h1 = (uint32_t)f;
    f = (uint64_t)h2 + st->pad[2] + (f >> 32);    h2 = (uint32_t)f;
    f = (uint64_t)h3 + st->pad[3] + (f >> 32);    h3 = (uint32_t)f;

    s_wr32le(mac + 0, h0);
    s_wr32le(mac + 4, h1);
    s_wr32le(mac + 8, h2);
    s_wr32le(mac + 12, h3);
    s_secure_zero(st, sizeof(*st));
}

/* Blob format: [4B magic "SMR1"][12B nonce][ciphertext][16B Poly1305 tag] */
static int simer_aead_decrypt(const uint8_t key[32],
                              const uint8_t *aad, size_t aad_len,
                              const uint8_t *blob, size_t blob_len,
                              uint8_t **out_plain, size_t *out_len) {
    if (!blob || blob_len < 4 + 12 + 16) return -1;
    if (blob[0] != 'S' || blob[1] != 'M' || blob[2] != 'R' || blob[3] != '1') return -2;

    const uint8_t *nonce = blob + 4;
    const uint8_t *ct = blob + 16;
    size_t ct_len = blob_len - 16 - 16;
    const uint8_t *tag = blob + blob_len - 16;

    uint8_t otk[64];
    simer_chacha20_block(key, 0, nonce, otk);

    simer_poly1305_ctx pctx;
    simer_poly1305_init(&pctx, otk);
    if (aad && aad_len > 0) {
        simer_poly1305_update(&pctx, aad, aad_len);
        simer_poly1305_pad16(&pctx, aad_len);
    }
    simer_poly1305_update(&pctx, ct, ct_len);
    simer_poly1305_pad16(&pctx, ct_len);
    uint8_t lens[16];
    s_wr64le(lens, (uint64_t)aad_len);
    s_wr64le(lens + 8, (uint64_t)ct_len);
    simer_poly1305_update(&pctx, lens, 16);

    uint8_t calc_tag[16];
    simer_poly1305_final(&pctx, calc_tag);
    s_secure_zero(otk, sizeof(otk));

    if (!s_ct_memeq(calc_tag, tag, 16)) {
        s_secure_zero(calc_tag, sizeof(calc_tag));
        return -3;
    }
    s_secure_zero(calc_tag, sizeof(calc_tag));

    uint8_t *plain = (uint8_t *)malloc(ct_len > 0 ? ct_len : 1);
    if (!plain) return -4;
    simer_chacha20_xor(key, 1, nonce, ct, plain, ct_len);
    *out_plain = plain;
    *out_len = ct_len;
    return 0;
}

static int simer_aead_encrypt(const uint8_t key[32],
                              const uint8_t nonce[12],
                              const uint8_t *aad, size_t aad_len,
                              const uint8_t *plain, size_t plain_len,
                              uint8_t **out_blob, size_t *out_len) {
    size_t total = 4 + 12 + plain_len + 16;
    uint8_t *blob = (uint8_t *)malloc(total);
    if (!blob) return -1;
    blob[0] = 'S'; blob[1] = 'M'; blob[2] = 'R'; blob[3] = '1';
    memcpy(blob + 4, nonce, 12);
    uint8_t *ct = blob + 16;
    if (plain_len > 0) {
        simer_chacha20_xor(key, 1, nonce, plain, ct, plain_len);
    }

    uint8_t otk[64];
    simer_chacha20_block(key, 0, nonce, otk);
    simer_poly1305_ctx pctx;
    simer_poly1305_init(&pctx, otk);
    if (aad && aad_len > 0) {
        simer_poly1305_update(&pctx, aad, aad_len);
        simer_poly1305_pad16(&pctx, aad_len);
    }
    simer_poly1305_update(&pctx, ct, plain_len);
    simer_poly1305_pad16(&pctx, plain_len);
    uint8_t lens[16];
    s_wr64le(lens, (uint64_t)aad_len);
    s_wr64le(lens + 8, (uint64_t)plain_len);
    simer_poly1305_update(&pctx, lens, 16);
    simer_poly1305_final(&pctx, blob + 16 + plain_len);
    s_secure_zero(otk, sizeof(otk));

    *out_blob = blob;
    *out_len = total;
    return 0;
}

#ifdef __ANDROID__
/* ============================================================================
 * 3. Pure-C APK ZIP & APK Signing Block v2/v3 Parser (Zero Java Calls)
 * ============================================================================ */
typedef struct {
    FILE *fp;
    uint64_t file_size;
    uint32_t cd_offset;
    uint32_t cd_size;
    uint8_t *cd_buf;
} simer_apk_t;

static void simer_apk_close(simer_apk_t *apk) {
    if (apk->cd_buf) { free(apk->cd_buf); apk->cd_buf = NULL; }
    if (apk->fp) { fclose(apk->fp); apk->fp = NULL; }
}

static int simer_apk_open(const char *path, simer_apk_t *apk) {
    memset(apk, 0, sizeof(*apk));
    FILE *fp = fopen(path, "rb");
    if (!fp) return -1;
    if (fseek(fp, 0, SEEK_END) != 0) { fclose(fp); return -2; }
    long sz = ftell(fp);
    if (sz < 22) { fclose(fp); return -3; }
    apk->fp = fp;
    apk->file_size = (uint64_t)sz;

    size_t tail_len = (apk->file_size > 65557ULL) ? 65557 : (size_t)apk->file_size;
    uint8_t *tail = (uint8_t *)malloc(tail_len);
    if (!tail) { simer_apk_close(apk); return -4; }
    if (fseek(fp, (long)(apk->file_size - tail_len), SEEK_SET) != 0
            || fread(tail, 1, tail_len, fp) != tail_len) {
        free(tail); simer_apk_close(apk); return -5;
    }

    int found = 0;
    for (int i = (int)tail_len - 22; i >= 0; i--) {
        if (tail[i] == 0x50 && tail[i+1] == 0x4b && tail[i+2] == 0x05 && tail[i+3] == 0x06) {
            uint16_t comment_len = s_rd16le(tail + i + 20);
            if ((size_t)(i + 22 + comment_len) == tail_len) {
                apk->cd_size = s_rd32le(tail + i + 12);
                apk->cd_offset = s_rd32le(tail + i + 16);
                found = 1;
                break;
            }
        }
    }
    free(tail);
    if (!found || (uint64_t)apk->cd_offset + apk->cd_size > apk->file_size || apk->cd_size > 32u * 1024u * 1024u) {
        simer_apk_close(apk);
        return -6;
    }

    apk->cd_buf = (uint8_t *)malloc(apk->cd_size);
    if (!apk->cd_buf) { simer_apk_close(apk); return -7; }
    if (fseek(fp, (long)apk->cd_offset, SEEK_SET) != 0
            || fread(apk->cd_buf, 1, apk->cd_size, fp) != apk->cd_size) {
        simer_apk_close(apk);
        return -8;
    }
    return 0;
}

/* Extracts & verifies X.509 certificate SHA-256 from APK Signing Block v2 (0x7109871a) & v3 (0xf05368c0).
 * Every present v2/v3 block must agree on the exact same certificate SHA-256. */
static int simer_apk_read_cert_sha256(const simer_apk_t *apk, uint8_t out_sha256[32]) {
    if (!apk || !apk->fp || apk->cd_offset < 32) return -1;
    uint8_t footer[24];
    if (fseek(apk->fp, (long)(apk->cd_offset - 24), SEEK_SET) != 0
            || fread(footer, 1, 24, apk->fp) != 24) return -2;

    /* Check "APK Sig Block 42" without plaintext string literal in .rodata */
    const uint8_t magic_xor[16] = {
        'A'^0x5a,'P'^0x5a,'K'^0x5a,' '^0x5a,'S'^0x5a,'i'^0x5a,'g'^0x5a,' '^0x5a,
        'B'^0x5a,'l'^0x5a,'o'^0x5a,'c'^0x5a,'k'^0x5a,' '^0x5a,'4'^0x5a,'2'^0x5a
    };
    for (int i = 0; i < 16; i++) {
        if ((footer[8 + i] ^ 0x5a) != magic_xor[i]) return -3;
    }

    uint64_t blk_size = s_rd64le(footer);
    if (blk_size < 24 || blk_size > 16ULL * 1024ULL * 1024ULL) return -4;
    if ((uint64_t)apk->cd_offset < blk_size + 8ULL) return -5;
    uint64_t blk_start = (uint64_t)apk->cd_offset - blk_size - 8ULL;

    uint8_t *blk = (uint8_t *)malloc((size_t)(blk_size + 8ULL));
    if (!blk) return -6;
    if (fseek(apk->fp, (long)blk_start, SEEK_SET) != 0
            || fread(blk, 1, (size_t)(blk_size + 8ULL), apk->fp) != (size_t)(blk_size + 8ULL)) {
        free(blk); return -7;
    }
    if (s_rd64le(blk) != blk_size) { free(blk); return -8; }

    int found_any = 0;
    uint8_t first_hash[32];
    size_t pos = 8;
    size_t end = (size_t)(blk_size + 8ULL - 24ULL);
    while (pos + 12 <= end) {
        uint64_t plen = s_rd64le(blk + pos);
        if (plen < 4 || pos + 8 + plen > end) break;
        uint32_t pid = s_rd32le(blk + pos + 8);
        const uint8_t *val = blk + pos + 12;
        size_t vlen = (size_t)(plen - 4);
        if (pid == 0x7109871au || pid == 0xf05368c0u) {
            size_t o = 0;
            if (o + 16 > vlen) { free(blk); return -9; }
            uint32_t signers_len = s_rd32le(val + o); o += 4;
            if (o + signers_len > vlen || signers_len < 12) { free(blk); return -10; }
            uint32_t signer_len = s_rd32le(val + o); o += 4;
            if (o + signer_len > vlen || signer_len < 8) { free(blk); return -11; }
            uint32_t sd_len = s_rd32le(val + o); o += 4;
            if (o + sd_len > vlen || sd_len < 8) { free(blk); return -12; }
            uint32_t digests_len = s_rd32le(val + o); o += 4;
            if (o + digests_len + 8 > vlen) { free(blk); return -13; }
            o += digests_len;
            uint32_t certs_len = s_rd32le(val + o); o += 4;
            if (o + certs_len > vlen || certs_len < 4) { free(blk); return -14; }
            uint32_t cert_len = s_rd32le(val + o); o += 4;
            if (cert_len == 0 || o + cert_len > vlen) { free(blk); return -15; }

            uint8_t h[32];
            simer_sha256(val + o, cert_len, h);
            if (!found_any) {
                memcpy(first_hash, h, 32);
                found_any = 1;
            } else if (!s_ct_memeq(first_hash, h, 32)) {
                free(blk);
                return -16;
            }
        }
        pos += (size_t)(8 + plen);
    }
    free(blk);
    if (!found_any) return -17;
    memcpy(out_sha256, first_hash, 32);
    return 0;
}

/* Finds a ZIP entry in Central Directory */
static int simer_apk_find_entry(const simer_apk_t *apk, const char *target_name,
                                uint16_t *out_method, uint32_t *out_comp_size,
                                uint32_t *out_uncomp_size, uint32_t *out_local_off) {
    size_t tlen = strlen(target_name);
    size_t pos = 0;
    while (pos + 46 <= apk->cd_size) {
        const uint8_t *e = apk->cd_buf + pos;
        if (e[0] != 0x50 || e[1] != 0x4b || e[2] != 0x01 || e[3] != 0x02) break;
        uint16_t method = s_rd16le(e + 10);
        uint32_t comp_sz = s_rd32le(e + 20);
        uint32_t uncomp_sz = s_rd32le(e + 24);
        uint16_t nlen = s_rd16le(e + 28);
        uint16_t elen = s_rd16le(e + 30);
        uint16_t clen = s_rd16le(e + 32);
        uint32_t loff = s_rd32le(e + 42);
        if (pos + 46 + nlen + elen + clen > apk->cd_size) break;
        if (nlen == tlen && memcmp(e + 46, target_name, tlen) == 0) {
            *out_method = method;
            *out_comp_size = comp_sz;
            *out_uncomp_size = uncomp_sz;
            *out_local_off = loff;
            return 0;
        }
        pos += 46 + nlen + elen + clen;
    }
    return -1;
}

static int simer_apk_seek_entry_data(const simer_apk_t *apk, uint32_t local_off, uint64_t *out_data_off) {
    uint8_t lh[30];
    if ((uint64_t)local_off + 30 > apk->file_size) return -1;
    if (fseek(apk->fp, (long)local_off, SEEK_SET) != 0 || fread(lh, 1, 30, apk->fp) != 30) return -2;
    if (lh[0] != 0x50 || lh[1] != 0x4b || lh[2] != 0x03 || lh[3] != 0x04) return -3;
    uint16_t nlen = s_rd16le(lh + 26);
    uint16_t elen = s_rd16le(lh + 28);
    uint64_t doff = (uint64_t)local_off + 30 + nlen + elen;
    if (doff > apk->file_size) return -4;
    if (fseek(apk->fp, (long)doff, SEEK_SET) != 0) return -5;
    *out_data_off = doff;
    return 0;
}

/* Streams a ZIP entry (STORED or DEFLATED) into SHA-256 using only 64 KB RAM */
static int simer_apk_hash_entry(const simer_apk_t *apk, const char *entry_name, uint8_t out_sha256[32]) {
    uint16_t method = 0; uint32_t comp_sz = 0, uncomp_sz = 0, loff = 0;
    if (simer_apk_find_entry(apk, entry_name, &method, &comp_sz, &uncomp_sz, &loff) != 0) return -1;
    uint64_t doff = 0;
    if (simer_apk_seek_entry_data(apk, loff, &doff) != 0) return -2;
    if (doff + comp_sz > apk->file_size) return -3;

    simer_sha256_ctx hctx;
    simer_sha256_init(&hctx);

    const size_t CHUNK = 32768;
    uint8_t *inbuf = (uint8_t *)malloc(CHUNK);
    if (!inbuf) return -4;

    if (method == 0) {
        uint32_t rem = comp_sz;
        while (rem > 0) {
            size_t want = rem > CHUNK ? CHUNK : rem;
            if (fread(inbuf, 1, want, apk->fp) != want) { free(inbuf); return -5; }
            simer_sha256_update(&hctx, inbuf, want);
            rem -= (uint32_t)want;
        }
        free(inbuf);
        simer_sha256_final(&hctx, out_sha256);
        return 0;
    } else if (method == 8) {
        uint8_t *outbuf = (uint8_t *)malloc(CHUNK);
        if (!outbuf) { free(inbuf); return -6; }
        z_stream zs;
        memset(&zs, 0, sizeof(zs));
        if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) { free(inbuf); free(outbuf); return -7; }
        uint32_t rem = comp_sz;
        uint64_t total_out = 0;
        int zret = Z_OK;
        while (rem > 0 || zret != Z_STREAM_END) {
            if (zs.avail_in == 0 && rem > 0) {
                size_t want = rem > CHUNK ? CHUNK : rem;
                if (fread(inbuf, 1, want, apk->fp) != want) {
                    inflateEnd(&zs); free(inbuf); free(outbuf); return -8;
                }
                zs.next_in = inbuf;
                zs.avail_in = (uInt)want;
                rem -= (uint32_t)want;
            }
            zs.next_out = outbuf;
            zs.avail_out = (uInt)CHUNK;
            zret = inflate(&zs, Z_NO_FLUSH);
            size_t have = CHUNK - zs.avail_out;
            if (have > 0) {
                simer_sha256_update(&hctx, outbuf, have);
                total_out += have;
            }
            if (zret == Z_STREAM_END) break;
            if (zret != Z_OK && zret != Z_BUF_ERROR) {
                inflateEnd(&zs); free(inbuf); free(outbuf); return -9;
            }
            if (zs.avail_in == 0 && rem == 0 && have == 0) break;
        }
        inflateEnd(&zs);
        free(inbuf);
        free(outbuf);
        if (total_out != uncomp_sz) return -10;
        simer_sha256_final(&hctx, out_sha256);
        return 0;
    }
    free(inbuf);
    return -11;
}

/* Extracts a ZIP entry (STORED or DEFLATED) into a malloc'd buffer */
static int simer_apk_read_entry(const simer_apk_t *apk, const char *entry_name,
                                uint8_t **out_buf, size_t *out_len) {
    uint16_t method = 0; uint32_t comp_sz = 0, uncomp_sz = 0, loff = 0;
    if (simer_apk_find_entry(apk, entry_name, &method, &comp_sz, &uncomp_sz, &loff) != 0) return -1;
    if (uncomp_sz > 16u * 1024u * 1024u) return -2;
    uint64_t doff = 0;
    if (simer_apk_seek_entry_data(apk, loff, &doff) != 0) return -3;
    if (doff + comp_sz > apk->file_size) return -4;

    uint8_t *dst = (uint8_t *)malloc(uncomp_sz > 0 ? uncomp_sz : 1);
    if (!dst) return -5;

    if (method == 0) {
        if (uncomp_sz > 0 && fread(dst, 1, uncomp_sz, apk->fp) != uncomp_sz) {
            free(dst); return -6;
        }
        *out_buf = dst;
        *out_len = uncomp_sz;
        return 0;
    } else if (method == 8) {
        uint8_t *comp = (uint8_t *)malloc(comp_sz > 0 ? comp_sz : 1);
        if (!comp) { free(dst); return -7; }
        if (comp_sz > 0 && fread(comp, 1, comp_sz, apk->fp) != comp_sz) {
            free(comp); free(dst); return -8;
        }
        z_stream zs;
        memset(&zs, 0, sizeof(zs));
        zs.next_in = comp;
        zs.avail_in = comp_sz;
        zs.next_out = dst;
        zs.avail_out = uncomp_sz;
        if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) { free(comp); free(dst); return -9; }
        int zret = inflate(&zs, Z_FINISH);
        inflateEnd(&zs);
        free(comp);
        if (zret != Z_STREAM_END || zs.total_out != uncomp_sz) {
            free(dst); return -10;
        }
        *out_buf = dst;
        *out_len = uncomp_sz;
        return 0;
    }
    free(dst);
    return -11;
}
#endif /* __ANDROID__ */

#endif /* SIMER_SHIELD_CRYPTO_H */
