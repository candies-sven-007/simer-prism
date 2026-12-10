#define SIMER_CORE_EXPORTS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winhttp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "simer_internal.h"

static wchar_t *utf8_to_wide_http(const char *s) {
    if (!s) return NULL;
    int len = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    if (len <= 0) return NULL;
    wchar_t *w = (wchar_t *)malloc((size_t)len * sizeof(wchar_t));
    if (!w) return NULL;
    MultiByteToWideChar(CP_UTF8, 0, s, -1, w, len);
    return w;
}

int simer_winhttp_request(const char *method, const char *url, const char **headers,
                          const uint8_t *body, size_t body_len,
                          uint32_t *out_status, uint8_t **out_rx, size_t *out_rx_len) {
    if (out_status) *out_status = 0;
    if (out_rx) *out_rx = NULL;
    if (out_rx_len) *out_rx_len = 0;
    if (!url || !*url) return -1;

    wchar_t *wUrl = utf8_to_wide_http(url);
    wchar_t *wMethod = utf8_to_wide_http(method ? method : "GET");
    if (!wUrl || !wMethod) {
        free(wUrl);
        free(wMethod);
        return -1;
    }

    URL_COMPONENTS urlComp;
    memset(&urlComp, 0, sizeof(urlComp));
    urlComp.dwStructSize = sizeof(urlComp);

    wchar_t host[256] = {0};
    wchar_t path[2048] = {0};
    urlComp.lpszHostName = host;
    urlComp.dwHostNameLength = 256;
    urlComp.lpszUrlPath = path;
    urlComp.dwUrlPathLength = 2048;

    if (!WinHttpCrackUrl(wUrl, (DWORD)wcslen(wUrl), 0, &urlComp)) {
        free(wUrl);
        free(wMethod);
        return -1;
    }

    HINTERNET hSession = WinHttpOpen(L"SimerDesktop/0.1.0",
                                     WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                                     WINHTTP_NO_PROXY_NAME,
                                     WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) {
        free(wUrl);
        free(wMethod);
        return -1;
    }

    WinHttpSetTimeouts(hSession, 10000, 10000, 15000, 20000);

    HINTERNET hConnect = WinHttpConnect(hSession, host, urlComp.nPort, 0);
    if (!hConnect) {
        WinHttpCloseHandle(hSession);
        free(wUrl);
        free(wMethod);
        return -1;
    }

    DWORD flags = (urlComp.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
    HINTERNET hRequest = WinHttpOpenRequest(hConnect, wMethod,
                                            path[0] ? path : L"/",
                                            NULL, WINHTTP_NO_REFERER,
                                            WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
    free(wUrl);
    free(wMethod);
    if (!hRequest) {
        WinHttpCloseHandle(hConnect);
        WinHttpCloseHandle(hSession);
        return -1;
    }

    if (headers) {
        for (int i = 0; headers[i] != NULL; i++) {
            wchar_t *wh = utf8_to_wide_http(headers[i]);
            if (wh) {
                WinHttpAddRequestHeaders(hRequest, wh, (ULONG)-1L,
                                         WINHTTP_ADDREQ_FLAG_ADD | WINHTTP_ADDREQ_FLAG_REPLACE);
                free(wh);
            }
        }
    }

    BOOL ok = WinHttpSendRequest(hRequest,
                                 WINHTTP_NO_ADDITIONAL_HEADERS, 0,
                                 (LPVOID)(body_len > 0 ? body : NULL),
                                 (DWORD)body_len, (DWORD)body_len, 0);
    if (ok) ok = WinHttpReceiveResponse(hRequest, NULL);
    if (!ok) {
        WinHttpCloseHandle(hRequest);
        WinHttpCloseHandle(hConnect);
        WinHttpCloseHandle(hSession);
        return -1;
    }

    DWORD status = 0;
    DWORD statusSize = sizeof(status);
    WinHttpQueryHeaders(hRequest, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                        WINHTTP_HEADER_NAME_BY_INDEX, &status, &statusSize, WINHTTP_NO_HEADER_INDEX);
    if (out_status) *out_status = (uint32_t)status;

    size_t cap = 4096;
    size_t total = 0;
    uint8_t *buf = (uint8_t *)malloc(cap);
    if (!buf) {
        WinHttpCloseHandle(hRequest);
        WinHttpCloseHandle(hConnect);
        WinHttpCloseHandle(hSession);
        return -1;
    }

    while (1) {
        DWORD avail = 0;
        if (!WinHttpQueryDataAvailable(hRequest, &avail) || avail == 0) break;
        if (total + avail + 1 > cap) {
            size_t new_cap = (cap * 2) + avail + 1;
            uint8_t *tmp = (uint8_t *)realloc(buf, new_cap);
            if (!tmp) {
                free(buf);
                WinHttpCloseHandle(hRequest);
                WinHttpCloseHandle(hConnect);
                WinHttpCloseHandle(hSession);
                return -1;
            }
            buf = tmp;
            cap = new_cap;
        }
        DWORD readBytes = 0;
        if (!WinHttpReadData(hRequest, buf + total, avail, &readBytes)) break;
        total += readBytes;
    }
    buf[total] = 0;

    WinHttpCloseHandle(hRequest);
    WinHttpCloseHandle(hConnect);
    WinHttpCloseHandle(hSession);

    if (out_rx) *out_rx = buf;
    else free(buf);
    if (out_rx_len) *out_rx_len = total;
    return 0;
}

static int lpac_http_transmit(struct euicc_ctx *ctx, const char *url, uint32_t *rcode,
                              uint8_t **rx, uint32_t *rx_len,
                              const uint8_t *tx, uint32_t tx_len, const char **headers) {
    (void)ctx;
    size_t out_len = 0;
    int rc = simer_winhttp_request("POST", url, headers, tx, tx_len, rcode, rx, &out_len);
    if (rx_len) *rx_len = (uint32_t)out_len;
    return rc;
}

void simer_winhttp_bind(struct euicc_http_interface *iface) {
    memset(iface, 0, sizeof(*iface));
    iface->transmit = lpac_http_transmit;
    iface->userdata = NULL;
}

void simer_winhttp_unbind(struct euicc_http_interface *iface) {
    memset(iface, 0, sizeof(*iface));
}
