#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "simer_core.h"

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *fp = fopen(path, "rb");
    if (!fp) return NULL;
    fseek(fp, 0, SEEK_END);
    long sz = ftell(fp);
    fseek(fp, 0, SEEK_SET);
    if (sz <= 0) {
        fclose(fp);
        return NULL;
    }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    if (!buf) {
        fclose(fp);
        return NULL;
    }
    size_t n = fread(buf, 1, (size_t)sz, fp);
    fclose(fp);
    *out_len = n;
    return buf;
}

int main(void) {
    int fails = 0;

    /* 1. PC/SC reader list */
    char *readers = simer_pcsc_list_readers();
    if (!readers || readers[0] != '[') {
        printf("[FAIL] 1. simer_pcsc_list_readers returned invalid output\n");
        fails++;
    } else {
        printf("[PASS] 1. simer_pcsc_list_readers: %s\n", readers);
    }
    simer_free(readers);

    /* 2. Offline .smr1 pack decryption */
    const char *smr1Path = "C:\\Users\\11638\\.gemini\\antigravity\\scratch\\simhub-my-fork\\dist\\Simer_Offline_Presets.smr1";
    size_t blobLen = 0;
    uint8_t *blob = read_file_bytes(smr1Path, &blobLen);
    if (!blob) {
        printf("[FAIL] 2. Cannot read %s\n", smr1Path);
        fails++;
    } else {
        size_t gzLen = 0;
        uint8_t *gz = simer_shield_open_offline_pack(blob, blobLen, &gzLen);
        free(blob);
        if (!gz || gzLen < 100 || gz[0] != 0x1f || gz[1] != 0x8b) {
            printf("[FAIL] 2. Offline pack decrypt failed or bad gzip magic\n");
            fails++;
        } else {
            printf("[PASS] 2. Offline pack decrypted: %zu B gzip (magic 1f 8b)\n", gzLen);
        }
        simer_free(gz);
    }

    /* 3. Live Edge API signed request + AEAD decrypt for PLMN 23433 */
    char *eps = simer_shield_endpoints();
    if (!eps || strlen(eps) < 10) {
        printf("[FAIL] 3. simer_shield_endpoints empty\n");
        fails++;
    } else {
        char ep0[256] = {0};
        const char *pipe = strchr(eps, '|');
        size_t firstLen = pipe ? (size_t)(pipe - eps) : strlen(eps);
        if (firstLen >= sizeof(ep0)) firstLen = sizeof(ep0) - 1;
        memcpy(ep0, eps, firstLen);

        char ts[32];
        long long tsVal = (long long)time(NULL);
        _snprintf(ts, sizeof(ts), "%lld", tsVal);
        uint8_t rnd[16];
        simer_cng_random(rnd, sizeof(rnd));
        char nonce[33];
        for (int i = 0; i < 16; i++) _snprintf(nonce + i * 2, 3, "%02x", rnd[i]);
        const char *did = "0123456789abcdef";
        char *sig = simer_shield_sign_request("23433", ts, nonce, did);

        char body[512];
        int bodyLen = _snprintf(body, sizeof(body),
            "{\"v\":1,\"plmn\":\"23433\",\"ts\":%lld,\"nonce\":\"%s\",\"did\":\"%s\",\"sig\":\"%s\"}",
            tsVal, nonce, did, sig ? sig : "");
        simer_free(sig);

        const char *hdrs[] = { "Content-Type: application/json", NULL };
        uint32_t status = 0;
        uint8_t *rx = NULL;
        size_t rxLen = 0;
        int rc = simer_winhttp_request("POST", ep0, hdrs, (const uint8_t *)body, (size_t)bodyLen, &status, &rx, &rxLen);
        if (rc != 0 || status != 200 || !rx) {
            printf("[FAIL] 3. Live edge HTTPS rc=%d status=%u\n", rc, status);
            fails++;
        } else {
            size_t plainLen = 0;
            uint8_t *plain = simer_shield_open_preset("23433", nonce, rx, rxLen, &plainLen);
            if (!plain || plainLen != 2148) {
                printf("[FAIL] 3. Live edge decrypt failed (plainLen=%zu)\n", plainLen);
                fails++;
            } else {
                printf("[PASS] 3. Live edge AEAD decrypt PLMN 23433: HTTP %u -> %zu B\n", status, plainLen);
            }
            simer_free(plain);
        }
        simer_free(rx);
    }
    simer_free(eps);

    /* 4. CNG AES-CBC + AES-GCM + HMAC round-trip */
    {
        uint8_t key[16] = {1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16};
        uint8_t iv[16]  = {16,15,14,13,12,11,10,9,8,7,6,5,4,3,2,1};
        uint8_t pt[32]  = "SimerWindows0.1.0_CNG_Test_Block";
        uint8_t ct[32]  = {0}, dec[32] = {0};
        size_t outLen = sizeof(ct);
        int okCbc = (simer_cng_aes_cbc(1, key, 16, iv, pt, 32, ct, &outLen) == 0);
        size_t decLen = sizeof(dec);
        okCbc = okCbc && (simer_cng_aes_cbc(0, key, 16, iv, ct, 32, dec, &decLen) == 0) && (memcmp(pt, dec, 32) == 0);

        uint8_t nonce[12] = {1,2,3,4,5,6,7,8,9,10,11,12};
        uint8_t aad[8] = {'s','i','m','e','r','g','c','m'};
        uint8_t tag[16] = {0};
        memset(ct, 0, sizeof(ct));
        memset(dec, 0, sizeof(dec));
        int okGcm = (simer_cng_aes_gcm(1, key, 16, nonce, aad, 8, pt, 32, tag, ct) == 0)
                 && (simer_cng_aes_gcm(0, key, 16, nonce, aad, 8, ct, 32, tag, dec) == 0)
                 && (memcmp(pt, dec, 32) == 0);

        uint8_t mac[64] = {0};
        size_t m1 = 64, m2 = 64, m3 = 64, m4 = 64;
        int okHmac = (simer_cng_hmac(1, key, 16, pt, 32, mac, &m1) == 0 && m1 == 16)
                  && (simer_cng_hmac(2, key, 16, pt, 32, mac, &m2) == 0 && m2 == 20)
                  && (simer_cng_hmac(3, key, 16, pt, 32, mac, &m3) == 0 && m3 == 32)
                  && (simer_cng_hmac(4, key, 16, pt, 32, mac, &m4) == 0 && m4 == 64);

        if (!okCbc || !okGcm || !okHmac) {
            printf("[FAIL] 4. CNG crypto round-trip (cbc=%d gcm=%d hmac=%d)\n", okCbc, okGcm, okHmac);
            fails++;
        } else {
            printf("[PASS] 4. CNG AES-CBC, AES-GCM & HMAC(MD5/SHA1/SHA256/SHA512) passed\n");
        }
    }

    /* 5. Audio device enumeration sanity */
    {
        char *aud = simer_audio_list_devices();
        if (!aud || !strstr(aud, "\"inputs\"")) {
            printf("[FAIL] 5. simer_audio_list_devices invalid\n");
            fails++;
        } else {
            printf("[PASS] 5. simer_audio_list_devices OK\n");
        }
        simer_free(aud);
    }

    return fails == 0 ? 0 : 1;
}
