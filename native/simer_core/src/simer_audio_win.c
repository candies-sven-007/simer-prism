#define SIMER_CORE_EXPORTS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <mmsystem.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "simer_internal.h"
#include "cJSON.h"

#define RING_CAP 32768
#define NUM_BUFS 8

typedef struct {
    CRITICAL_SECTION cs;
    int cs_init;
    int running;
    int muted;
    int sample_rate;
    int frame_samples;
    HWAVEIN hWaveIn;
    HWAVEOUT hWaveOut;
    WAVEHDR inHdrs[NUM_BUFS];
    int16_t *inBufs[NUM_BUFS];
    int16_t rxRing[RING_CAP];
    size_t rxHead;
    size_t rxTail;
    size_t rxCount;
} AudioState;

static AudioState g_audio = {0};

static void ensure_cs(void) {
    if (!g_audio.cs_init) {
        InitializeCriticalSection(&g_audio.cs);
        g_audio.cs_init = 1;
    }
}

static char *wide_to_utf8_aud(const wchar_t *w) {
    if (!w) return simer_strdup("");
    int len = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
    if (len <= 0) return simer_strdup("");
    char *s = (char *)malloc((size_t)len);
    if (s) WideCharToMultiByte(CP_UTF8, 0, w, -1, s, len, NULL, NULL);
    return s;
}

char *simer_audio_list_devices(void) {
    cJSON *root = cJSON_CreateObject();
    cJSON *ins = cJSON_CreateArray();
    cJSON *outs = cJSON_CreateArray();

    UINT nIn = waveInGetNumDevs();
    for (UINT i = 0; i < nIn; i++) {
        WAVEINCAPSW caps;
        if (waveInGetDevCapsW(i, &caps, sizeof(caps)) == MMSYSERR_NOERROR) {
            cJSON *o = cJSON_CreateObject();
            cJSON_AddNumberToObject(o, "id", (double)i);
            char *name = wide_to_utf8_aud(caps.szPname);
            cJSON_AddStringToObject(o, "name", name ? name : "");
            if (name) free(name);
            cJSON_AddItemToArray(ins, o);
        }
    }

    UINT nOut = waveOutGetNumDevs();
    for (UINT i = 0; i < nOut; i++) {
        WAVEOUTCAPSW caps;
        if (waveOutGetDevCapsW(i, &caps, sizeof(caps)) == MMSYSERR_NOERROR) {
            cJSON *o = cJSON_CreateObject();
            cJSON_AddNumberToObject(o, "id", (double)i);
            char *name = wide_to_utf8_aud(caps.szPname);
            cJSON_AddStringToObject(o, "name", name ? name : "");
            if (name) free(name);
            cJSON_AddItemToArray(outs, o);
        }
    }

    cJSON_AddItemToObject(root, "inputs", ins);
    cJSON_AddItemToObject(root, "outputs", outs);
    char *s = cJSON_PrintUnformatted(root);
    cJSON_Delete(root);
    return s;
}

static void CALLBACK wave_in_proc(HWAVEIN hwi, UINT uMsg, DWORD_PTR dwInstance, DWORD_PTR dwParam1, DWORD_PTR dwParam2) {
    (void)dwInstance; (void)dwParam2;
    if (uMsg != WIM_DATA || !g_audio.running) return;
    WAVEHDR *hdr = (WAVEHDR *)dwParam1;
    if (hdr && hdr->dwBytesRecorded > 0 && !g_audio.muted) {
        int samples = (int)(hdr->dwBytesRecorded / sizeof(int16_t));
        const int16_t *pcm = (const int16_t *)hdr->lpData;
        EnterCriticalSection(&g_audio.cs);
        for (int i = 0; i < samples; i++) {
            if (g_audio.rxCount < RING_CAP) {
                g_audio.rxRing[g_audio.rxHead] = pcm[i];
                g_audio.rxHead = (g_audio.rxHead + 1) % RING_CAP;
                g_audio.rxCount++;
            }
        }
        LeaveCriticalSection(&g_audio.cs);
    }
    if (g_audio.running && hdr) {
        waveInAddBuffer(hwi, hdr, sizeof(WAVEHDR));
    }
}

static void CALLBACK wave_out_proc(HWAVEOUT hwo, UINT uMsg, DWORD_PTR dwInstance, DWORD_PTR dwParam1, DWORD_PTR dwParam2) {
    (void)hwo; (void)dwInstance; (void)dwParam2;
    if (uMsg == WOM_DONE) {
        WAVEHDR *hdr = (WAVEHDR *)dwParam1;
        if (hdr) {
            if (hdr->lpData) free(hdr->lpData);
            free(hdr);
        }
    }
}

int simer_audio_start(int sample_rate, int in_dev_id, int out_dev_id) {
    ensure_cs();
    simer_audio_stop();

    if (sample_rate != 8000 && sample_rate != 16000) sample_rate = 16000;
    g_audio.sample_rate = sample_rate;
    g_audio.frame_samples = sample_rate / 50; /* 20ms */
    g_audio.rxHead = g_audio.rxTail = g_audio.rxCount = 0;
    g_audio.muted = 0;

    WAVEFORMATEX wfx;
    memset(&wfx, 0, sizeof(wfx));
    wfx.wFormatTag = WAVE_FORMAT_PCM;
    wfx.nChannels = 1;
    wfx.nSamplesPerSec = (DWORD)sample_rate;
    wfx.wBitsPerSample = 16;
    wfx.nBlockAlign = 2;
    wfx.nAvgBytesPerSec = (DWORD)(sample_rate * 2);

    UINT inDev = (in_dev_id < 0) ? WAVE_MAPPER : (UINT)in_dev_id;
    UINT outDev = (out_dev_id < 0) ? WAVE_MAPPER : (UINT)out_dev_id;

    if (waveOutOpen(&g_audio.hWaveOut, outDev, &wfx, (DWORD_PTR)wave_out_proc, 0, CALLBACK_FUNCTION) != MMSYSERR_NOERROR) {
        g_audio.hWaveOut = NULL;
    }

    if (waveInOpen(&g_audio.hWaveIn, inDev, &wfx, (DWORD_PTR)wave_in_proc, 0, CALLBACK_FUNCTION) == MMSYSERR_NOERROR) {
        g_audio.running = 1;
        DWORD bufBytes = (DWORD)(g_audio.frame_samples * sizeof(int16_t));
        for (int i = 0; i < NUM_BUFS; i++) {
            g_audio.inBufs[i] = (int16_t *)calloc((size_t)g_audio.frame_samples, sizeof(int16_t));
            memset(&g_audio.inHdrs[i], 0, sizeof(WAVEHDR));
            g_audio.inHdrs[i].lpData = (LPSTR)g_audio.inBufs[i];
            g_audio.inHdrs[i].dwBufferLength = bufBytes;
            waveInPrepareHeader(g_audio.hWaveIn, &g_audio.inHdrs[i], sizeof(WAVEHDR));
            waveInAddBuffer(g_audio.hWaveIn, &g_audio.inHdrs[i], sizeof(WAVEHDR));
        }
        waveInStart(g_audio.hWaveIn);
    } else {
        g_audio.hWaveIn = NULL;
        g_audio.running = (g_audio.hWaveOut != NULL) ? 1 : 0;
    }

    return g_audio.running ? 0 : -1;
}

void simer_audio_stop(void) {
    ensure_cs();
    g_audio.running = 0;
    if (g_audio.hWaveIn) {
        waveInStop(g_audio.hWaveIn);
        waveInReset(g_audio.hWaveIn);
        for (int i = 0; i < NUM_BUFS; i++) {
            waveInUnprepareHeader(g_audio.hWaveIn, &g_audio.inHdrs[i], sizeof(WAVEHDR));
            if (g_audio.inBufs[i]) {
                free(g_audio.inBufs[i]);
                g_audio.inBufs[i] = NULL;
            }
        }
        waveInClose(g_audio.hWaveIn);
        g_audio.hWaveIn = NULL;
    }
    if (g_audio.hWaveOut) {
        waveOutReset(g_audio.hWaveOut);
        waveOutClose(g_audio.hWaveOut);
        g_audio.hWaveOut = NULL;
    }
}

int simer_audio_write_pcm(const int16_t *samples, int count) {
    if (!g_audio.running || !g_audio.hWaveOut || !samples || count <= 0) return -1;
    DWORD bytes = (DWORD)(count * sizeof(int16_t));
    int16_t *copy = (int16_t *)malloc(bytes);
    WAVEHDR *hdr = (WAVEHDR *)calloc(1, sizeof(WAVEHDR));
    if (!copy || !hdr) {
        free(copy);
        free(hdr);
        return -1;
    }
    memcpy(copy, samples, bytes);
    hdr->lpData = (LPSTR)copy;
    hdr->dwBufferLength = bytes;
    if (waveOutPrepareHeader(g_audio.hWaveOut, hdr, sizeof(WAVEHDR)) != MMSYSERR_NOERROR) {
        free(copy);
        free(hdr);
        return -1;
    }
    if (waveOutWrite(g_audio.hWaveOut, hdr, sizeof(WAVEHDR)) != MMSYSERR_NOERROR) {
        waveOutUnprepareHeader(g_audio.hWaveOut, hdr, sizeof(WAVEHDR));
        free(copy);
        free(hdr);
        return -1;
    }
    return count;
}

int simer_audio_read_pcm(int16_t *out_buf, int max_samples) {
    if (!g_audio.running || !out_buf || max_samples <= 0) return 0;
    ensure_cs();
    EnterCriticalSection(&g_audio.cs);
    int n = 0;
    while (n < max_samples && g_audio.rxCount > 0) {
        out_buf[n++] = g_audio.rxRing[g_audio.rxTail];
        g_audio.rxTail = (g_audio.rxTail + 1) % RING_CAP;
        g_audio.rxCount--;
    }
    LeaveCriticalSection(&g_audio.cs);
    return n;
}

void simer_audio_set_mute(int muted) {
    g_audio.muted = muted ? 1 : 0;
}

void simer_audio_play_dtmf(char digit_char, int duration_ms) {
    if (!g_audio.running || !g_audio.hWaveOut) return;
    double f1 = 0.0, f2 = 0.0;
    switch (digit_char) {
        case '1': f1 = 697; f2 = 1209; break;
        case '2': f1 = 697; f2 = 1336; break;
        case '3': f1 = 697; f2 = 1477; break;
        case '4': f1 = 770; f2 = 1209; break;
        case '5': f1 = 770; f2 = 1336; break;
        case '6': f1 = 770; f2 = 1477; break;
        case '7': f1 = 852; f2 = 1209; break;
        case '8': f1 = 852; f2 = 1336; break;
        case '9': f1 = 852; f2 = 1477; break;
        case '*': f1 = 941; f2 = 1209; break;
        case '0': f1 = 941; f2 = 1336; break;
        case '#': f1 = 941; f2 = 1477; break;
        default: return;
    }
    if (duration_ms <= 0 || duration_ms > 500) duration_ms = 120;
    int sr = g_audio.sample_rate > 0 ? g_audio.sample_rate : 16000;
    int n = (sr * duration_ms) / 1000;
    int16_t *pcm = (int16_t *)malloc((size_t)n * sizeof(int16_t));
    if (!pcm) return;
    const double twoPi = 6.283185307179586;
    for (int i = 0; i < n; i++) {
        double t = (double)i / (double)sr;
        double s = 0.5 * (sin(twoPi * f1 * t) + sin(twoPi * f2 * t));
        pcm[i] = (int16_t)(s * 8000.0);
    }
    simer_audio_write_pcm(pcm, n);
    free(pcm);
}
