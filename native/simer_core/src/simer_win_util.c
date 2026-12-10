#define SIMER_CORE_EXPORTS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <commdlg.h>
#include <stdlib.h>
#include <string.h>

#include "simer_internal.h"

static wchar_t *utf8_to_wide_dlg(const char *s) {
    if (!s) return NULL;
    int len = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    if (len <= 0) return NULL;
    wchar_t *w = (wchar_t *)malloc((size_t)len * sizeof(wchar_t));
    if (w) MultiByteToWideChar(CP_UTF8, 0, s, -1, w, len);
    return w;
}

static char *wide_to_utf8_dlg(const wchar_t *w) {
    if (!w) return NULL;
    int len = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
    if (len <= 0) return NULL;
    char *s = (char *)malloc((size_t)len);
    if (s) WideCharToMultiByte(CP_UTF8, 0, w, -1, s, len, NULL, NULL);
    return s;
}

/* Convert pipe-delimited filter "Simer Pack (*.smr1)|*.smr1|All (*.*)|*.*" to double-null wide string */
static wchar_t *parse_filter(const char *filter_utf8) {
    const char *src = (filter_utf8 && *filter_utf8) ? filter_utf8 : "All Files (*.*)|*.*";
    size_t slen = strlen(src);
    int wlen = MultiByteToWideChar(CP_UTF8, 0, src, (int)slen, NULL, 0);
    wchar_t *buf = (wchar_t *)calloc((size_t)wlen + 2, sizeof(wchar_t));
    if (!buf) return NULL;
    MultiByteToWideChar(CP_UTF8, 0, src, (int)slen, buf, wlen);
    for (int i = 0; i < wlen; i++) {
        if (buf[i] == L'|') buf[i] = L'\0';
    }
    return buf;
}

char *simer_win_open_file_dialog(const char *title_utf8, const char *filter_utf8) {
    wchar_t pathBuf[MAX_PATH * 2] = {0};
    wchar_t *wTitle = utf8_to_wide_dlg(title_utf8 ? title_utf8 : "Open File");
    wchar_t *wFilter = parse_filter(filter_utf8);

    OPENFILENAMEW ofn;
    memset(&ofn, 0, sizeof(ofn));
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = GetActiveWindow();
    ofn.lpstrFilter = wFilter;
    ofn.lpstrFile = pathBuf;
    ofn.nMaxFile = sizeof(pathBuf) / sizeof(wchar_t);
    ofn.lpstrTitle = wTitle;
    ofn.Flags = OFN_PATHMUSTEXIST | OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR;

    char *res = NULL;
    if (GetOpenFileNameW(&ofn)) {
        res = wide_to_utf8_dlg(pathBuf);
    }
    free(wTitle);
    free(wFilter);
    return res;
}

char *simer_win_save_file_dialog(const char *title_utf8, const char *filter_utf8, const char *default_name_utf8) {
    wchar_t pathBuf[MAX_PATH * 2] = {0};
    if (default_name_utf8 && *default_name_utf8) {
        wchar_t *wDef = utf8_to_wide_dlg(default_name_utf8);
        if (wDef) {
            wcsncpy_s(pathBuf, sizeof(pathBuf) / sizeof(wchar_t), wDef, _TRUNCATE);
            free(wDef);
        }
    }
    wchar_t *wTitle = utf8_to_wide_dlg(title_utf8 ? title_utf8 : "Save File");
    wchar_t *wFilter = parse_filter(filter_utf8);

    OPENFILENAMEW ofn;
    memset(&ofn, 0, sizeof(ofn));
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = GetActiveWindow();
    ofn.lpstrFilter = wFilter;
    ofn.lpstrFile = pathBuf;
    ofn.nMaxFile = sizeof(pathBuf) / sizeof(wchar_t);
    ofn.lpstrTitle = wTitle;
    ofn.Flags = OFN_OVERWRITEPROMPT | OFN_NOCHANGEDIR;

    char *res = NULL;
    if (GetSaveFileNameW(&ofn)) {
        res = wide_to_utf8_dlg(pathBuf);
    }
    free(wTitle);
    free(wFilter);
    return res;
}
