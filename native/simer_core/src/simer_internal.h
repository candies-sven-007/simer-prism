#ifndef SIMER_INTERNAL_H
#define SIMER_INTERNAL_H

#include "simer_core.h"
#include "euicc/interface.h"

#ifdef __cplusplus
extern "C" {
#endif

char *simer_strdup(const char *s);
int simer_hex_to_bytes(const char *hex, uint8_t *out, size_t max_len);
void simer_bytes_to_hex(const uint8_t *in, size_t len, char *out);

void simer_pcsc_bind_apdu(struct euicc_apdu_interface *iface, const char *reader_name);
void simer_pcsc_unbind_apdu(struct euicc_apdu_interface *iface);

void simer_winhttp_bind(struct euicc_http_interface *iface);
void simer_winhttp_unbind(struct euicc_http_interface *iface);

#ifdef __cplusplus
}
#endif

#endif /* SIMER_INTERNAL_H */
