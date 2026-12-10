#define SIMER_CORE_EXPORTS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winscard.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

#include "simer_internal.h"
#include "euicc/euicc.h"
#include "cJSON.h"

void simer_free(void *ptr) {
    if (ptr) free(ptr);
}

char *simer_strdup(const char *s) {
    if (!s) return NULL;
    size_t len = strlen(s);
    char *copy = (char *)malloc(len + 1);
    if (copy) memcpy(copy, s, len + 1);
    return copy;
}

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

int simer_hex_to_bytes(const char *hex, uint8_t *out, size_t max_len) {
    if (!hex || !out) return -1;
    size_t count = 0;
    while (*hex) {
        while (*hex && isspace((unsigned char)*hex)) hex++;
        if (!*hex) break;
        int hi = hex_nibble(*hex++);
        if (hi < 0 || !*hex) return -1;
        int lo = hex_nibble(*hex++);
        if (lo < 0) return -1;
        if (count >= max_len) return -1;
        out[count++] = (uint8_t)((hi << 4) | lo);
    }
    return (int)count;
}

void simer_bytes_to_hex(const uint8_t *in, size_t len, char *out) {
    static const char HEX[] = "0123456789ABCDEF";
    for (size_t i = 0; i < len; i++) {
        out[i * 2] = HEX[(in[i] >> 4) & 0x0F];
        out[i * 2 + 1] = HEX[in[i] & 0x0F];
    }
    out[len * 2] = '\0';
}

static wchar_t *utf8_to_wide(const char *s) {
    if (!s) return NULL;
    int len = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    if (len <= 0) return NULL;
    wchar_t *w = (wchar_t *)malloc((size_t)len * sizeof(wchar_t));
    if (!w) return NULL;
    MultiByteToWideChar(CP_UTF8, 0, s, -1, w, len);
    return w;
}

static char *wide_to_utf8(const wchar_t *w) {
    if (!w) return NULL;
    int len = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
    if (len <= 0) return NULL;
    char *s = (char *)malloc((size_t)len);
    if (!s) return NULL;
    WideCharToMultiByte(CP_UTF8, 0, w, -1, s, len, NULL, NULL);
    return s;
}

typedef struct {
    SCARDCONTEXT hContext;
    SCARDHANDLE hCard;
    DWORD activeProtocol;
    char *readerName;
    uint8_t atr[64];
    DWORD atrLen;
} PcscSession;

static int pcsc_transmit_raw(PcscSession *sess, const uint8_t *tx, uint32_t tx_len,
                             uint8_t **rx_out, uint32_t *rx_len_out) {
    *rx_out = NULL;
    *rx_len_out = 0;
    if (!sess || !sess->hCard || !tx || tx_len < 4) return -1;

    const SCARD_IO_REQUEST *pci = (sess->activeProtocol == SCARD_PROTOCOL_T0)
                                    ? SCARD_PCI_T0
                                    : SCARD_PCI_T1;

    uint8_t cmd_buf[512];
    if (tx_len > sizeof(cmd_buf)) return -1;
    memcpy(cmd_buf, tx, tx_len);

    uint8_t *acc = (uint8_t *)malloc(4096);
    if (!acc) return -1;
    size_t acc_cap = 4096;
    size_t acc_len = 0;

    uint8_t resp[512];
    DWORD resp_len = sizeof(resp);
    LONG rc = SCardTransmit(sess->hCard, pci, cmd_buf, tx_len, NULL, resp, &resp_len);

    /* Handle 6C XX (wrong Le) on T=0 / T=1 */
    if (rc == SCARD_S_SUCCESS && resp_len == 2 && resp[0] == 0x6C && tx_len >= 5) {
        cmd_buf[tx_len - 1] = resp[1];
        resp_len = sizeof(resp);
        rc = SCardTransmit(sess->hCard, pci, cmd_buf, tx_len, NULL, resp, &resp_len);
    }

    if (rc != SCARD_S_SUCCESS || resp_len < 2) {
        free(acc);
        return -1;
    }

    while (1) {
        DWORD data_len = resp_len - 2;
        uint8_t sw1 = resp[resp_len - 2];
        uint8_t sw2 = resp[resp_len - 1];

        if (acc_len + data_len + 2 > acc_cap) {
            size_t new_cap = (acc_cap * 2) + data_len + 2;
            uint8_t *tmp = (uint8_t *)realloc(acc, new_cap);
            if (!tmp) {
                free(acc);
                return -1;
            }
            acc = tmp;
            acc_cap = new_cap;
        }
        if (data_len > 0) {
            memcpy(acc + acc_len, resp, data_len);
            acc_len += data_len;
        }

        if (sw1 == 0x61) {
            uint8_t get_resp_cla = (tx[0] & 0x40) ? (uint8_t)(tx[0] & 0x4F) : (uint8_t)(tx[0] & 0x03);
            uint8_t get_resp[5] = { get_resp_cla, 0xC0, 0x00, 0x00, sw2 };
            resp_len = sizeof(resp);
            rc = SCardTransmit(sess->hCard, pci, get_resp, sizeof(get_resp), NULL, resp, &resp_len);
            if (rc != SCARD_S_SUCCESS || resp_len < 2) {
                free(acc);
                return -1;
            }
            continue;
        }

        acc[acc_len++] = sw1;
        acc[acc_len++] = sw2;
        break;
    }

    *rx_out = acc;
    *rx_len_out = (uint32_t)acc_len;
    return 0;
}

char *simer_pcsc_list_readers(void) {
    cJSON *arr = cJSON_CreateArray();
    SCARDCONTEXT hCtx = 0;
    LONG rc = SCardEstablishContext(SCARD_SCOPE_USER, NULL, NULL, &hCtx);
    if (rc != SCARD_S_SUCCESS) {
        char *out = cJSON_PrintUnformatted(arr);
        cJSON_Delete(arr);
        return out;
    }

    LPWSTR readers = NULL;
    DWORD cch = SCARD_AUTOALLOCATE;
    rc = SCardListReadersW(hCtx, NULL, (LPWSTR)&readers, &cch);
    if (rc == SCARD_S_SUCCESS && readers) {
        /* Count readers */
        int count = 0;
        for (LPWSTR p = readers; *p; p += wcslen(p) + 1) count++;

        if (count > 0) {
            SCARD_READERSTATEW *states = (SCARD_READERSTATEW *)calloc((size_t)count, sizeof(SCARD_READERSTATEW));
            if (states) {
                int idx = 0;
                for (LPWSTR p = readers; *p; p += wcslen(p) + 1) {
                    states[idx].szReader = p;
                    states[idx].dwCurrentState = SCARD_STATE_UNAWARE;
                    idx++;
                }
                SCardGetStatusChangeW(hCtx, 0, states, (DWORD)count);
                for (int i = 0; i < count; i++) {
                    cJSON *obj = cJSON_CreateObject();
                    char *name_u8 = wide_to_utf8(states[i].szReader);
                    cJSON_AddStringToObject(obj, "name", name_u8 ? name_u8 : "");
                    if (name_u8) free(name_u8);

                    DWORD st = states[i].dwEventState;
                    const char *stateStr = "unknown";
                    if (st & SCARD_STATE_EMPTY) stateStr = "empty";
                    else if (st & SCARD_STATE_INUSE) stateStr = "in_use";
                    else if (st & SCARD_STATE_PRESENT) stateStr = "present";
                    else if (st & SCARD_STATE_MUTE) stateStr = "mute";
                    cJSON_AddStringToObject(obj, "state", stateStr);

                    char atrHex[129] = {0};
                    if ((st & SCARD_STATE_PRESENT) && states[i].cbAtr > 0 && states[i].cbAtr <= 64) {
                        simer_bytes_to_hex(states[i].rgbAtr, states[i].cbAtr, atrHex);
                    }
                    cJSON_AddStringToObject(obj, "atr", atrHex);
                    cJSON_AddItemToArray(arr, obj);
                }
                free(states);
            }
        }
        SCardFreeMemory(hCtx, readers);
    }

    SCardReleaseContext(hCtx);
    char *out = cJSON_PrintUnformatted(arr);
    cJSON_Delete(arr);
    return out;
}

void *simer_pcsc_open(const char *reader_name) {
    if (!reader_name || !*reader_name) return NULL;
    wchar_t *wname = utf8_to_wide(reader_name);
    if (!wname) return NULL;

    PcscSession *sess = (PcscSession *)calloc(1, sizeof(PcscSession));
    if (!sess) {
        free(wname);
        return NULL;
    }

    LONG rc = SCardEstablishContext(SCARD_SCOPE_USER, NULL, NULL, &sess->hContext);
    if (rc != SCARD_S_SUCCESS) {
        free(wname);
        free(sess);
        return NULL;
    }

    rc = SCardConnectW(sess->hContext, wname, SCARD_SHARE_SHARED,
                       SCARD_PROTOCOL_T0 | SCARD_PROTOCOL_T1,
                       &sess->hCard, &sess->activeProtocol);
    free(wname);
    if (rc != SCARD_S_SUCCESS) {
        SCardReleaseContext(sess->hContext);
        free(sess);
        return NULL;
    }

    sess->readerName = simer_strdup(reader_name);
    sess->atrLen = sizeof(sess->atr);
    DWORD state = 0, proto = 0;
    WCHAR tmpName[256];
    DWORD tmpNameLen = 256;
    if (SCardStatusW(sess->hCard, tmpName, &tmpNameLen, &state, &proto, sess->atr, &sess->atrLen) != SCARD_S_SUCCESS) {
        sess->atrLen = 0;
    }
    return sess;
}

void simer_pcsc_close(void *handle) {
    if (!handle) return;
    PcscSession *sess = (PcscSession *)handle;
    if (sess->hCard) SCardDisconnect(sess->hCard, SCARD_LEAVE_CARD);
    if (sess->hContext) SCardReleaseContext(sess->hContext);
    if (sess->readerName) free(sess->readerName);
    free(sess);
}

int simer_pcsc_reset_card(const char *reader_name) {
    if (!reader_name || !*reader_name) return -1;
    wchar_t *wname = utf8_to_wide(reader_name);
    if (!wname) return -1;

    SCARDCONTEXT hCtx = 0;
    LONG rc = SCardEstablishContext(SCARD_SCOPE_USER, NULL, NULL, &hCtx);
    if (rc != SCARD_S_SUCCESS) {
        free(wname);
        return -1;
    }

    SCARDHANDLE hCard = 0;
    DWORD proto = 0;
    rc = SCardConnectW(hCtx, wname, SCARD_SHARE_SHARED,
                       SCARD_PROTOCOL_T0 | SCARD_PROTOCOL_T1, &hCard, &proto);
    free(wname);
    if (rc != SCARD_S_SUCCESS) {
        SCardReleaseContext(hCtx);
        return -1;
    }

    DWORD activeProto = 0;
    rc = SCardReconnect(hCard, SCARD_SHARE_SHARED,
                        SCARD_PROTOCOL_T0 | SCARD_PROTOCOL_T1,
                        SCARD_UNPOWER_CARD, &activeProto);
    if (rc != SCARD_S_SUCCESS) {
        rc = SCardReconnect(hCard, SCARD_SHARE_SHARED,
                            SCARD_PROTOCOL_T0 | SCARD_PROTOCOL_T1,
                            SCARD_RESET_CARD, &activeProto);
    }

    SCardDisconnect(hCard, SCARD_LEAVE_CARD);
    SCardReleaseContext(hCtx);
    Sleep(500);
    return (rc == SCARD_S_SUCCESS) ? 0 : -1;
}

char *simer_pcsc_get_atr(void *handle) {
    if (!handle) return simer_strdup("");
    PcscSession *sess = (PcscSession *)handle;
    char *hex = (char *)malloc(sess->atrLen * 2 + 1);
    if (!hex) return NULL;
    simer_bytes_to_hex(sess->atr, sess->atrLen, hex);
    return hex;
}

int simer_pcsc_open_channel(void *handle, const char *aid_hex) {
    if (!handle || !aid_hex) return -1;
    PcscSession *sess = (PcscSession *)handle;
    uint8_t aid[32];
    int aid_len = simer_hex_to_bytes(aid_hex, aid, sizeof(aid));
    if (aid_len <= 0 || aid_len > 16) return -1;

    uint8_t manage_ch[5] = { 0x00, 0x70, 0x00, 0x00, 0x01 };
    uint8_t *rx = NULL;
    uint32_t rx_len = 0;
    if (pcsc_transmit_raw(sess, manage_ch, 5, &rx, &rx_len) != 0) return -1;
    if (rx_len < 3 || rx[rx_len - 2] != 0x90 || rx[rx_len - 1] != 0x00) {
        free(rx);
        return -1;
    }
    int ch = rx[0] & 0x0F;
    free(rx);

    uint8_t sel[22];
    uint8_t cla = (ch <= 3) ? (uint8_t)(ch & 0x03) : (uint8_t)(0x40 | ((ch - 4) & 0x0F));
    sel[0] = cla;
    sel[1] = 0xA4;
    sel[2] = 0x04;
    sel[3] = 0x00;
    sel[4] = (uint8_t)aid_len;
    memcpy(sel + 5, aid, (size_t)aid_len);

    if (pcsc_transmit_raw(sess, sel, (uint32_t)(5 + aid_len), &rx, &rx_len) != 0) {
        simer_pcsc_close_channel(handle, ch);
        return -1;
    }
    if (rx_len < 2 || (rx[rx_len - 2] != 0x90 && rx[rx_len - 2] != 0x61)) {
        free(rx);
        simer_pcsc_close_channel(handle, ch);
        return -1;
    }
    free(rx);
    return ch;
}

void simer_pcsc_close_channel(void *handle, int channel) {
    if (!handle || channel <= 0) return;
    PcscSession *sess = (PcscSession *)handle;
    uint8_t apdu[5] = { 0x00, 0x70, 0x80, (uint8_t)(channel & 0xFF), 0x00 };
    uint8_t *rx = NULL;
    uint32_t rx_len = 0;
    if (pcsc_transmit_raw(sess, apdu, 5, &rx, &rx_len) == 0 && rx) {
        free(rx);
    }
}

char *simer_pcsc_transmit(void *handle, const char *apdu_hex) {
    if (!handle || !apdu_hex) return NULL;
    PcscSession *sess = (PcscSession *)handle;
    uint8_t tx[512];
    int tx_len = simer_hex_to_bytes(apdu_hex, tx, sizeof(tx));
    if (tx_len < 4) return NULL;

    uint8_t *rx = NULL;
    uint32_t rx_len = 0;
    if (pcsc_transmit_raw(sess, tx, (uint32_t)tx_len, &rx, &rx_len) != 0) return NULL;
    char *out = (char *)malloc(rx_len * 2 + 1);
    if (out) simer_bytes_to_hex(rx, rx_len, out);
    free(rx);
    return out;
}

/* ==== LPAC euicc_apdu_interface glue ==== */

typedef struct {
    char *reader_name;
    PcscSession *sess;
} LpacPcscUd;

static int lpac_apdu_connect(struct euicc_ctx *ctx) {
    LpacPcscUd *ud = (LpacPcscUd *)ctx->apdu.interface->userdata;
    if (!ud || !ud->reader_name) return -1;
    if (ud->sess) {
        simer_pcsc_close(ud->sess);
        ud->sess = NULL;
    }
    ud->sess = (PcscSession *)simer_pcsc_open(ud->reader_name);
    if (!ud->sess) return -1;

    /* Clean any stale logical channels 1..3 */
    for (int ch = 1; ch <= 3; ch++) {
        simer_pcsc_close_channel(ud->sess, ch);
    }
    /* TERMINAL CAPABILITIES per GSMA SGP.22 / lpac pcsc.c */
    static const uint8_t TERM_CAP[15] = {
        0x80, 0xAA, 0x00, 0x00, 0x0A, 0xA9, 0x08, 0x81, 0x00, 0x82, 0x01, 0x01, 0x83, 0x01, 0x07
    };
    uint8_t *rx = NULL;
    uint32_t rx_len = 0;
    if (pcsc_transmit_raw(ud->sess, TERM_CAP, sizeof(TERM_CAP), &rx, &rx_len) == 0 && rx) {
        free(rx);
    }
    return 0;
}

static void lpac_apdu_disconnect(struct euicc_ctx *ctx) {
    LpacPcscUd *ud = (LpacPcscUd *)ctx->apdu.interface->userdata;
    if (ud && ud->sess) {
        simer_pcsc_close(ud->sess);
        ud->sess = NULL;
    }
}

static int lpac_apdu_open_channel(struct euicc_ctx *ctx, const uint8_t *aid, uint8_t aid_len) {
    LpacPcscUd *ud = (LpacPcscUd *)ctx->apdu.interface->userdata;
    if (!ud || !ud->sess || !aid || aid_len == 0 || aid_len > 16) return -1;
    char aidHex[33];
    simer_bytes_to_hex(aid, aid_len, aidHex);
    return simer_pcsc_open_channel(ud->sess, aidHex);
}

static void lpac_apdu_close_channel(struct euicc_ctx *ctx, uint8_t channel) {
    LpacPcscUd *ud = (LpacPcscUd *)ctx->apdu.interface->userdata;
    if (ud && ud->sess) {
        simer_pcsc_close_channel(ud->sess, (int)channel);
    }
}

static int lpac_apdu_transmit(struct euicc_ctx *ctx, uint8_t **rx, uint32_t *rx_len,
                              const uint8_t *tx, uint32_t tx_len) {
    LpacPcscUd *ud = (LpacPcscUd *)ctx->apdu.interface->userdata;
    if (!ud || !ud->sess) return -1;
    return pcsc_transmit_raw(ud->sess, tx, tx_len, rx, rx_len);
}

void simer_pcsc_bind_apdu(struct euicc_apdu_interface *iface, const char *reader_name) {
    memset(iface, 0, sizeof(*iface));
    LpacPcscUd *ud = (LpacPcscUd *)calloc(1, sizeof(LpacPcscUd));
    ud->reader_name = simer_strdup(reader_name ? reader_name : "");
    iface->connect = lpac_apdu_connect;
    iface->disconnect = lpac_apdu_disconnect;
    iface->logic_channel_open = lpac_apdu_open_channel;
    iface->logic_channel_close = lpac_apdu_close_channel;
    iface->transmit = lpac_apdu_transmit;
    iface->userdata = ud;
}

void simer_pcsc_unbind_apdu(struct euicc_apdu_interface *iface) {
    if (!iface || !iface->userdata) return;
    LpacPcscUd *ud = (LpacPcscUd *)iface->userdata;
    if (ud->sess) simer_pcsc_close(ud->sess);
    if (ud->reader_name) free(ud->reader_name);
    free(ud);
    iface->userdata = NULL;
}
