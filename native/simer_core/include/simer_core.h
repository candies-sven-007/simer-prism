#ifndef SIMER_CORE_H
#define SIMER_CORE_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifdef _WIN32
  #ifdef SIMER_CORE_EXPORTS
    #define SIMER_API __declspec(dllexport)
  #else
    #define SIMER_API __declspec(dllimport)
  #endif
#else
  #define SIMER_API
#endif

/* Memory */
SIMER_API void simer_free(void *ptr);

/* PC/SC Smart Card (winscard.dll) */
SIMER_API char *simer_pcsc_list_readers(void);
SIMER_API void *simer_pcsc_open(const char *reader_name);
SIMER_API void simer_pcsc_close(void *handle);
SIMER_API char *simer_pcsc_get_atr(void *handle);
SIMER_API int simer_pcsc_open_channel(void *handle, const char *aid_hex);
SIMER_API void simer_pcsc_close_channel(void *handle, int channel);
SIMER_API char *simer_pcsc_transmit(void *handle, const char *apdu_hex);
SIMER_API int simer_pcsc_reset_card(const char *reader_name);

/* LPAC eSIM Management */
SIMER_API char *simer_lpac_chip_info(const char *reader_name, const char *isdr_aid_hex);
SIMER_API char *simer_lpac_list_profiles(const char *reader_name, const char *isdr_aid_hex);
SIMER_API char *simer_lpac_enable_profile(const char *reader_name, const char *isdr_aid_hex, const char *iccid, int refresh);
SIMER_API char *simer_lpac_disable_profile(const char *reader_name, const char *isdr_aid_hex, const char *iccid, int refresh);
SIMER_API char *simer_lpac_delete_profile(const char *reader_name, const char *isdr_aid_hex, const char *iccid);
SIMER_API char *simer_lpac_set_nickname(const char *reader_name, const char *isdr_aid_hex, const char *iccid, const char *nickname);
SIMER_API char *simer_lpac_download_profile(const char *reader_name, const char *isdr_aid_hex, const char *smdp, const char *matching_id, const char *confirm_code, const char *imei);
SIMER_API char *simer_lpac_list_notifications(const char *reader_name, const char *isdr_aid_hex);
SIMER_API char *simer_lpac_process_notification(const char *reader_name, const char *isdr_aid_hex, int seq_number, int remove_after);
SIMER_API char *simer_lpac_remove_notification(const char *reader_name, const char *isdr_aid_hex, int seq_number);

/* Shield Crypto & Cloud Resilience */
SIMER_API char *simer_shield_endpoints(void);
SIMER_API char *simer_shield_sign_request(const char *plmn, const char *ts, const char *nonce_hex32, const char *did_hex);
SIMER_API uint8_t *simer_shield_open_preset(const char *plmn, const char *nonce_hex32, const uint8_t *blob, size_t blob_len, size_t *out_len);
SIMER_API uint8_t *simer_shield_open_offline_pack(const uint8_t *blob, size_t blob_len, size_t *out_len);
SIMER_API uint8_t *simer_shield_seal_cache(const char *plmn, const uint8_t *plain, size_t plain_len, size_t *out_len);
SIMER_API uint8_t *simer_shield_open_cache(const char *plmn, const uint8_t *blob, size_t blob_len, size_t *out_len);

/* Windows CNG Crypto (bcrypt.dll) */
SIMER_API int simer_cng_random(uint8_t *out_buf, size_t len);
SIMER_API int simer_cng_aes_cbc(int encrypt, const uint8_t *key, size_t key_len, const uint8_t *iv16, const uint8_t *in_buf, size_t in_len, uint8_t *out_buf, size_t *out_len);
SIMER_API int simer_cng_aes_gcm(int encrypt, const uint8_t *key, size_t key_len, const uint8_t *nonce12, const uint8_t *aad, size_t aad_len, const uint8_t *in_buf, size_t in_len, uint8_t *tag16, uint8_t *out_buf);
SIMER_API int simer_cng_hmac(int alg_id, const uint8_t *key, size_t key_len, const uint8_t *data, size_t data_len, uint8_t *out_buf, size_t *out_len);
SIMER_API int simer_cng_hash(int alg_id, const uint8_t *data, size_t data_len, uint8_t *out_buf, size_t *out_len);

/* WinHTTP Helper (for testing & SM-DP+) */
SIMER_API int simer_winhttp_request(const char *method, const char *url, const char **headers, const uint8_t *body, size_t body_len, uint32_t *out_status, uint8_t **out_rx, size_t *out_rx_len);

/* WinMM Full-Duplex Audio (winmm.dll) */
SIMER_API char *simer_audio_list_devices(void);
SIMER_API int simer_audio_start(int sample_rate, int in_dev_id, int out_dev_id);
SIMER_API void simer_audio_stop(void);
SIMER_API int simer_audio_write_pcm(const int16_t *samples, int count);
SIMER_API int simer_audio_read_pcm(int16_t *out_buf, int max_samples);
SIMER_API void simer_audio_set_mute(int muted);
SIMER_API void simer_audio_play_dtmf(char digit_char, int duration_ms);

/* Win32 File Dialogs (comdlg32.dll) */
SIMER_API char *simer_win_open_file_dialog(const char *title_utf8, const char *filter_utf8);
SIMER_API char *simer_win_save_file_dialog(const char *title_utf8, const char *filter_utf8, const char *default_name_utf8);

#ifdef __cplusplus
}
#endif

#endif /* SIMER_CORE_H */
