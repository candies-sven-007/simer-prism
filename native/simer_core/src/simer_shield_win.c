#define SIMER_CORE_EXPORTS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "simer_internal.h"
#include "simer_shield_crypto.h"
#include "simer_win_keys.h"

char *simer_shield_endpoints(void) {
    char *buf = (char *)malloc(W_ENDPOINTS_LEN + 1);
    if (!buf) return NULL;
    w_unmask((uint8_t *)buf, W_ENDPOINTS_ENC, W_ENDPOINTS_MSK, W_ENDPOINTS_LEN);
    buf[W_ENDPOINTS_LEN] = '\0';
    return buf;
}

char *simer_shield_sign_request(const char *plmn, const char *ts, const char *nonce_hex32, const char *did_hex) {
    if (!plmn || !ts || !nonce_hex32 || !did_hex) return NULL;
    uint8_t key[W_API_KEY_LEN];
    w_unmask(key, W_API_KEY_ENC, W_API_KEY_MSK, W_API_KEY_LEN);

    char msg[256];
    int n = _snprintf(msg, sizeof(msg), "simer-v1|%s|%s|%s|%s", plmn, ts, nonce_hex32, did_hex);
    if (n <= 0 || (size_t)n >= sizeof(msg)) {
        s_secure_zero(key, sizeof(key));
        return NULL;
    }

    uint8_t mac[32];
    simer_hmac_sha256(key, sizeof(key), (const uint8_t *)msg, (size_t)n, mac);
    s_secure_zero(key, sizeof(key));

    char *hex = (char *)malloc(65);
    if (!hex) return NULL;
    static const char HEX_L[] = "0123456789abcdef";
    for (int i = 0; i < 32; i++) {
        hex[i * 2] = HEX_L[(mac[i] >> 4) & 0x0F];
        hex[i * 2 + 1] = HEX_L[mac[i] & 0x0F];
    }
    hex[64] = '\0';
    return hex;
}

static uint8_t *open_smr1_with_key(const uint8_t key[32], const char *aad_str,
                                   const uint8_t *blob, size_t blob_len, size_t *out_len) {
    if (out_len) *out_len = 0;
    uint8_t *plain = NULL;
    size_t plen = 0;
    int rc = simer_aead_decrypt(
        key,
        (const uint8_t *)aad_str, aad_str ? strlen(aad_str) : 0,
        blob, blob_len,
        &plain, &plen);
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

uint8_t *simer_shield_open_preset(const char *plmn, const char *nonce_hex32, const uint8_t *blob, size_t blob_len, size_t *out_len) {
    if (!plmn || !nonce_hex32) return NULL;
    uint8_t nonce_bytes[16];
    if (simer_hex_to_bytes(nonce_hex32, nonce_bytes, sizeof(nonce_bytes)) != 16) return NULL;

    uint8_t api_key[W_API_KEY_LEN];
    w_unmask(api_key, W_API_KEY_ENC, W_API_KEY_MSK, W_API_KEY_LEN);

    uint8_t kmat[32 + 4 + 16];
    memcpy(kmat, api_key, 32);
    memcpy(kmat + 32, "resp", 4);
    memcpy(kmat + 36, nonce_bytes, 16);
    s_secure_zero(api_key, sizeof(api_key));

    uint8_t resp_key[32];
    simer_sha256(kmat, sizeof(kmat), resp_key);
    s_secure_zero(kmat, sizeof(kmat));

    char aad[64];
    _snprintf(aad, sizeof(aad), "vp:%s", plmn);
    uint8_t *res = open_smr1_with_key(resp_key, aad, blob, blob_len, out_len);
    s_secure_zero(resp_key, sizeof(resp_key));
    return res;
}

uint8_t *simer_shield_open_offline_pack(const uint8_t *blob, size_t blob_len, size_t *out_len) {
    uint8_t key[W_PACK_KEY_LEN];
    w_unmask(key, W_PACK_KEY_ENC, W_PACK_KEY_MSK, W_PACK_KEY_LEN);
    uint8_t *res = open_smr1_with_key(key, "pack:v1", blob, blob_len, out_len);
    s_secure_zero(key, sizeof(key));
    return res;
}

uint8_t *simer_shield_seal_cache(const char *plmn, const uint8_t *plain, size_t plain_len, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!plmn || !plain) return NULL;

    uint8_t key[W_CACHE_KEY_LEN];
    w_unmask(key, W_CACHE_KEY_ENC, W_CACHE_KEY_MSK, W_CACHE_KEY_LEN);

    uint8_t nonce[12];
    if (BCryptGenRandom(NULL, nonce, sizeof(nonce), BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
        s_secure_zero(key, sizeof(key));
        return NULL;
    }

    char aad[64];
    _snprintf(aad, sizeof(aad), "wincache:%s", plmn);

    uint8_t *blob = NULL;
    size_t blob_len = 0;
    int rc = simer_aead_encrypt(
        key, nonce,
        (const uint8_t *)aad, strlen(aad),
        plain, plain_len,
        &blob, &blob_len);
    s_secure_zero(key, sizeof(key));
    if (rc != 0 || !blob) return NULL;
    if (out_len) *out_len = blob_len;
    return blob;
}

uint8_t *simer_shield_open_cache(const char *plmn, const uint8_t *blob, size_t blob_len, size_t *out_len) {
    if (!plmn) return NULL;
    uint8_t key[W_CACHE_KEY_LEN];
    w_unmask(key, W_CACHE_KEY_ENC, W_CACHE_KEY_MSK, W_CACHE_KEY_LEN);

    char aad[64];
    _snprintf(aad, sizeof(aad), "wincache:%s", plmn);
    uint8_t *res = open_smr1_with_key(key, aad, blob, blob_len, out_len);
    s_secure_zero(key, sizeof(key));
    return res;
}
