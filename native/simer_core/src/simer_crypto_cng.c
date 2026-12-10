#define SIMER_CORE_EXPORTS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <stdlib.h>
#include <string.h>

#include "simer_core.h"

#ifndef NT_SUCCESS
#define NT_SUCCESS(Status) (((NTSTATUS)(Status)) >= 0)
#endif

static LPCWSTR alg_id_to_wstr(int alg_id) {
    switch (alg_id) {
        case 1: return BCRYPT_MD5_ALGORITHM;
        case 2: return BCRYPT_SHA1_ALGORITHM;
        case 3: return BCRYPT_SHA256_ALGORITHM;
        case 4: return BCRYPT_SHA512_ALGORITHM;
        default: return NULL;
    }
}

int simer_cng_random(uint8_t *out_buf, size_t len) {
    if (!out_buf || len == 0) return -1;
    NTSTATUS st = BCryptGenRandom(NULL, out_buf, (ULONG)len, BCRYPT_USE_SYSTEM_PREFERRED_RNG);
    return NT_SUCCESS(st) ? 0 : -1;
}

int simer_cng_aes_cbc(int encrypt, const uint8_t *key, size_t key_len,
                      const uint8_t *iv16, const uint8_t *in_buf, size_t in_len,
                      uint8_t *out_buf, size_t *out_len) {
    if (!key || !iv16 || !in_buf || !out_buf || !out_len) return -1;
    BCRYPT_ALG_HANDLE hAlg = NULL;
    BCRYPT_KEY_HANDLE hKey = NULL;
    NTSTATUS st = BCryptOpenAlgorithmProvider(&hAlg, BCRYPT_AES_ALGORITHM, NULL, 0);
    if (!NT_SUCCESS(st)) return -1;

    st = BCryptSetProperty(hAlg, BCRYPT_CHAINING_MODE, (PUCHAR)BCRYPT_CHAIN_MODE_CBC,
                           sizeof(BCRYPT_CHAIN_MODE_CBC), 0);
    if (!NT_SUCCESS(st)) {
        BCryptCloseAlgorithmProvider(hAlg, 0);
        return -1;
    }

    st = BCryptGenerateSymmetricKey(hAlg, &hKey, NULL, 0, (PUCHAR)key, (ULONG)key_len, 0);
    if (!NT_SUCCESS(st)) {
        BCryptCloseAlgorithmProvider(hAlg, 0);
        return -1;
    }

    uint8_t iv[16];
    memcpy(iv, iv16, 16);
    ULONG cbResult = 0;

    if (encrypt) {
        st = BCryptEncrypt(hKey, (PUCHAR)in_buf, (ULONG)in_len, NULL, iv, 16,
                           out_buf, (ULONG)*out_len, &cbResult, 0);
    } else {
        st = BCryptDecrypt(hKey, (PUCHAR)in_buf, (ULONG)in_len, NULL, iv, 16,
                           out_buf, (ULONG)*out_len, &cbResult, 0);
    }

    BCryptDestroyKey(hKey);
    BCryptCloseAlgorithmProvider(hAlg, 0);
    if (!NT_SUCCESS(st)) return -1;
    *out_len = (size_t)cbResult;
    return 0;
}

int simer_cng_aes_gcm(int encrypt, const uint8_t *key, size_t key_len,
                      const uint8_t *nonce12, const uint8_t *aad, size_t aad_len,
                      const uint8_t *in_buf, size_t in_len,
                      uint8_t *tag16, uint8_t *out_buf) {
    if (!key || !nonce12 || !tag16 || (!in_buf && in_len > 0) || (!out_buf && in_len > 0)) return -1;
    BCRYPT_ALG_HANDLE hAlg = NULL;
    BCRYPT_KEY_HANDLE hKey = NULL;
    NTSTATUS st = BCryptOpenAlgorithmProvider(&hAlg, BCRYPT_AES_ALGORITHM, NULL, 0);
    if (!NT_SUCCESS(st)) return -1;

    st = BCryptSetProperty(hAlg, BCRYPT_CHAINING_MODE, (PUCHAR)BCRYPT_CHAIN_MODE_GCM,
                           sizeof(BCRYPT_CHAIN_MODE_GCM), 0);
    if (!NT_SUCCESS(st)) {
        BCryptCloseAlgorithmProvider(hAlg, 0);
        return -1;
    }

    st = BCryptGenerateSymmetricKey(hAlg, &hKey, NULL, 0, (PUCHAR)key, (ULONG)key_len, 0);
    if (!NT_SUCCESS(st)) {
        BCryptCloseAlgorithmProvider(hAlg, 0);
        return -1;
    }

    BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO authInfo;
    BCRYPT_INIT_AUTH_MODE_INFO(authInfo);
    authInfo.pbNonce = (PUCHAR)nonce12;
    authInfo.cbNonce = 12;
    authInfo.pbAuthData = (PUCHAR)(aad_len > 0 ? aad : NULL);
    authInfo.cbAuthData = (ULONG)aad_len;
    authInfo.pbTag = tag16;
    authInfo.cbTag = 16;

    ULONG cbResult = 0;
    if (encrypt) {
        st = BCryptEncrypt(hKey, (PUCHAR)in_buf, (ULONG)in_len, &authInfo, NULL, 0,
                           out_buf, (ULONG)in_len, &cbResult, 0);
    } else {
        st = BCryptDecrypt(hKey, (PUCHAR)in_buf, (ULONG)in_len, &authInfo, NULL, 0,
                           out_buf, (ULONG)in_len, &cbResult, 0);
    }

    BCryptDestroyKey(hKey);
    BCryptCloseAlgorithmProvider(hAlg, 0);
    return NT_SUCCESS(st) ? 0 : -1;
}

int simer_cng_hmac(int alg_id, const uint8_t *key, size_t key_len,
                   const uint8_t *data, size_t data_len,
                   uint8_t *out_buf, size_t *out_len) {
    LPCWSTR alg = alg_id_to_wstr(alg_id);
    if (!alg || !out_buf || !out_len) return -1;

    BCRYPT_ALG_HANDLE hAlg = NULL;
    BCRYPT_HASH_HANDLE hHash = NULL;
    NTSTATUS st = BCryptOpenAlgorithmProvider(&hAlg, alg, NULL, BCRYPT_ALG_HANDLE_HMAC_FLAG);
    if (!NT_SUCCESS(st)) return -1;

    DWORD hashLen = 0, cbData = 0;
    st = BCryptGetProperty(hAlg, BCRYPT_HASH_LENGTH, (PUCHAR)&hashLen, sizeof(hashLen), &cbData, 0);
    if (!NT_SUCCESS(st) || *out_len < hashLen) {
        BCryptCloseAlgorithmProvider(hAlg, 0);
        return -1;
    }

    st = BCryptCreateHash(hAlg, &hHash, NULL, 0, (PUCHAR)key, (ULONG)key_len, 0);
    if (NT_SUCCESS(st) && data && data_len > 0) {
        st = BCryptHashData(hHash, (PUCHAR)data, (ULONG)data_len, 0);
    }
    if (NT_SUCCESS(st)) {
        st = BCryptFinishHash(hHash, out_buf, hashLen, 0);
    }

    if (hHash) BCryptDestroyHash(hHash);
    BCryptCloseAlgorithmProvider(hAlg, 0);
    if (!NT_SUCCESS(st)) return -1;
    *out_len = (size_t)hashLen;
    return 0;
}

int simer_cng_hash(int alg_id, const uint8_t *data, size_t data_len,
                   uint8_t *out_buf, size_t *out_len) {
    LPCWSTR alg = alg_id_to_wstr(alg_id);
    if (!alg || !out_buf || !out_len) return -1;

    BCRYPT_ALG_HANDLE hAlg = NULL;
    BCRYPT_HASH_HANDLE hHash = NULL;
    NTSTATUS st = BCryptOpenAlgorithmProvider(&hAlg, alg, NULL, 0);
    if (!NT_SUCCESS(st)) return -1;

    DWORD hashLen = 0, cbData = 0;
    st = BCryptGetProperty(hAlg, BCRYPT_HASH_LENGTH, (PUCHAR)&hashLen, sizeof(hashLen), &cbData, 0);
    if (!NT_SUCCESS(st) || *out_len < hashLen) {
        BCryptCloseAlgorithmProvider(hAlg, 0);
        return -1;
    }

    st = BCryptCreateHash(hAlg, &hHash, NULL, 0, NULL, 0, 0);
    if (NT_SUCCESS(st) && data && data_len > 0) {
        st = BCryptHashData(hHash, (PUCHAR)data, (ULONG)data_len, 0);
    }
    if (NT_SUCCESS(st)) {
        st = BCryptFinishHash(hHash, out_buf, hashLen, 0);
    }

    if (hHash) BCryptDestroyHash(hHash);
    BCryptCloseAlgorithmProvider(hAlg, 0);
    if (!NT_SUCCESS(st)) return -1;
    *out_len = (size_t)hashLen;
    return 0;
}
