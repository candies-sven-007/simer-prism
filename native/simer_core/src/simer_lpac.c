#define SIMER_CORE_EXPORTS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>

#ifdef _MSC_VER
int asprintf(char **strp, const char *fmt, ...) {
    va_list ap, ap2;
    va_start(ap, fmt);
    va_copy(ap2, ap);
    int len = _vscprintf(fmt, ap);
    va_end(ap);
    if (len < 0) {
        va_end(ap2);
        *strp = NULL;
        return -1;
    }
    char *buf = (char *)malloc((size_t)len + 1);
    if (!buf) {
        va_end(ap2);
        *strp = NULL;
        return -1;
    }
    vsnprintf(buf, (size_t)len + 1, fmt, ap2);
    va_end(ap2);
    *strp = buf;
    return len;
}
#endif

#include "simer_internal.h"
#include "euicc/euicc.h"
#include "euicc/es10a.h"
#include "euicc/es10b.h"
#include "euicc/es10c.h"
#include "euicc/es10c_ex.h"
#include "euicc/es9p.h"
#include "cJSON.h"

static const char *CANDIDATE_ISDR_AIDS[] = {
    "A0000005591010FFFFFFFF8900000100", /* GSMA standard */
    "A06573746B6D65FFFFFFFF4953442D52", /* eSTK / ESTKme */
    "A0000005591010FFFFFFFF8900000200",
    "A000000559104C696E6B00000100",     /* Link / 5ber */
    "A0000006281010FFFFFFFF8900000100",
    NULL
};

static char *json_err(const char *msg, int code) {
    cJSON *r = cJSON_CreateObject();
    cJSON_AddBoolToObject(r, "ok", 0);
    cJSON_AddNumberToObject(r, "code", code);
    cJSON_AddStringToObject(r, "error", msg ? msg : "unknown error");
    char *s = cJSON_PrintUnformatted(r);
    cJSON_Delete(r);
    return s;
}

static const char *state_to_str(enum es10c_profile_state st) {
    switch (st) {
        case ES10C_PROFILE_STATE_ENABLED:  return "enabled";
        case ES10C_PROFILE_STATE_DISABLED: return "disabled";
        default: return "unknown";
    }
}

static const char *class_to_str(enum es10c_profile_class cl) {
    switch (cl) {
        case ES10C_PROFILE_CLASS_TEST:         return "test";
        case ES10C_PROFILE_CLASS_PROVISIONING: return "provisioning";
        case ES10C_PROFILE_CLASS_OPERATIONAL:  return "operational";
        default: return "unknown";
    }
}

static const char *op_to_str(enum es10b_profile_management_operation op) {
    switch (op) {
        case ES10B_PROFILE_MANAGEMENT_OPERATION_INSTALL: return "install";
        case ES10B_PROFILE_MANAGEMENT_OPERATION_ENABLE:  return "enable";
        case ES10B_PROFILE_MANAGEMENT_OPERATION_DISABLE: return "disable";
        case ES10B_PROFILE_MANAGEMENT_OPERATION_DELETE:  return "delete";
        default: return "unknown";
    }
}

static void add_str_array(cJSON *parent, const char *key, char **arr) {
    cJSON *a = cJSON_CreateArray();
    if (arr) {
        for (int i = 0; arr[i] != NULL; i++) {
            cJSON_AddItemToArray(a, cJSON_CreateString(arr[i]));
        }
    }
    cJSON_AddItemToObject(parent, key, a);
}

static int open_euicc_ctx(const char *reader_name, const char *isdr_aid_hex,
                          struct euicc_apdu_interface *apdu_if,
                          struct euicc_http_interface *http_if,
                          struct euicc_ctx *ctx,
                          uint8_t aid_buf[16],
                          char used_aid_hex[33]) {
    if (!reader_name || !*reader_name) return -1;

    if (isdr_aid_hex && *isdr_aid_hex) {
        int alen = simer_hex_to_bytes(isdr_aid_hex, aid_buf, 16);
        if (alen <= 0) return -1;
        simer_pcsc_bind_apdu(apdu_if, reader_name);
        simer_winhttp_bind(http_if);
        memset(ctx, 0, sizeof(*ctx));
        ctx->apdu.interface = apdu_if;
        ctx->http.interface = http_if;
        ctx->aid = aid_buf;
        ctx->aid_len = (uint8_t)alen;
        ctx->es10x_mss = 60;
        if (euicc_init(ctx) == 0) {
            simer_bytes_to_hex(aid_buf, (size_t)alen, used_aid_hex);
            return 0;
        }
        euicc_fini(ctx);
        simer_pcsc_unbind_apdu(apdu_if);
        simer_winhttp_unbind(http_if);
        return -1;
    }

    for (int i = 0; CANDIDATE_ISDR_AIDS[i] != NULL; i++) {
        int alen = simer_hex_to_bytes(CANDIDATE_ISDR_AIDS[i], aid_buf, 16);
        if (alen <= 0) continue;
        simer_pcsc_bind_apdu(apdu_if, reader_name);
        simer_winhttp_bind(http_if);
        memset(ctx, 0, sizeof(*ctx));
        ctx->apdu.interface = apdu_if;
        ctx->http.interface = http_if;
        ctx->aid = aid_buf;
        ctx->aid_len = (uint8_t)alen;
        ctx->es10x_mss = 60;
        if (euicc_init(ctx) == 0) {
            simer_bytes_to_hex(aid_buf, (size_t)alen, used_aid_hex);
            return 0;
        }
        euicc_fini(ctx);
        simer_pcsc_unbind_apdu(apdu_if);
        simer_winhttp_unbind(http_if);
    }
    return -1;
}

static void close_euicc_ctx(struct euicc_ctx *ctx,
                            struct euicc_apdu_interface *apdu_if,
                            struct euicc_http_interface *http_if) {
    euicc_http_cleanup(ctx);
    euicc_fini(ctx);
    simer_pcsc_unbind_apdu(apdu_if);
    simer_winhttp_unbind(http_if);
}

char *simer_lpac_chip_info(const char *reader_name, const char *isdr_aid_hex) {
    struct euicc_apdu_interface apdu_if;
    struct euicc_http_interface http_if;
    struct euicc_ctx ctx;
    uint8_t aid_buf[16];
    char used_aid[33] = {0};

    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0) {
        return json_err("euicc_init failed (no ISD-R / reader)", -1);
    }

    char *eid = NULL;
    int r_eid = es10c_get_eid(&ctx, &eid);
    if (r_eid < 0) {
        close_euicc_ctx(&ctx, &apdu_if, &http_if);
        return json_err("es10c_get_eid failed", r_eid);
    }

    cJSON *root = cJSON_CreateObject();
    cJSON_AddBoolToObject(root, "ok", 1);
    cJSON_AddStringToObject(root, "eid", eid ? eid : "");
    cJSON_AddStringToObject(root, "isdrAid", used_aid);
    if (eid) free(eid);

    struct es10c_ex_euiccinfo2 info2;
    memset(&info2, 0, sizeof(info2));
    if (es10c_ex_get_euiccinfo2(&ctx, &info2) == 0) {
        cJSON *j2 = cJSON_CreateObject();
        cJSON_AddStringToObject(j2, "profileVersion", info2.profileVersion ? info2.profileVersion : "");
        cJSON_AddStringToObject(j2, "svn", info2.svn ? info2.svn : "");
        cJSON_AddStringToObject(j2, "euiccFirmwareVer", info2.euiccFirmwareVer ? info2.euiccFirmwareVer : "");
        cJSON_AddNumberToObject(j2, "installedApplication", (double)info2.extCardResource.installedApplication);
        cJSON_AddNumberToObject(j2, "freeNonVolatileMemory", (double)info2.extCardResource.freeNonVolatileMemory);
        cJSON_AddNumberToObject(j2, "freeVolatileMemory", (double)info2.extCardResource.freeVolatileMemory);
        cJSON_AddStringToObject(j2, "sasAcreditationNumber", info2.sasAcreditationNumber ? info2.sasAcreditationNumber : "");
        cJSON_AddStringToObject(j2, "ppVersion", info2.ppVersion ? info2.ppVersion : "");
        add_str_array(j2, "ciVerify", info2.euiccCiPKIdListForVerification);
        add_str_array(j2, "ciSign", info2.euiccCiPKIdListForSigning);
        cJSON_AddItemToObject(root, "info2", j2);
        es10c_ex_euiccinfo2_free(&info2);
    }

    struct es10a_euicc_configured_addresses addr;
    memset(&addr, 0, sizeof(addr));
    if (es10a_get_euicc_configured_addresses(&ctx, &addr) == 0) {
        cJSON *ja = cJSON_CreateObject();
        cJSON_AddStringToObject(ja, "defaultDp", addr.defaultDpAddress ? addr.defaultDpAddress : "");
        cJSON_AddStringToObject(ja, "rootDs", addr.rootDsAddress ? addr.rootDsAddress : "");
        cJSON_AddItemToObject(root, "addresses", ja);
        es10a_euicc_configured_addresses_free(&addr);
    }

    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    char *s = cJSON_PrintUnformatted(root);
    cJSON_Delete(root);
    return s;
}

char *simer_lpac_list_profiles(const char *reader_name, const char *isdr_aid_hex) {
    struct euicc_apdu_interface apdu_if;
    struct euicc_http_interface http_if;
    struct euicc_ctx ctx;
    uint8_t aid_buf[16];
    char used_aid[33] = {0};

    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0) {
        return json_err("euicc_init failed", -1);
    }

    struct es10c_profile_info_list *list = NULL;
    int ret = es10c_get_profiles_info(&ctx, &list);
    close_euicc_ctx(&ctx, &apdu_if, &http_if);

    if (ret < 0) return json_err("es10c_get_profiles_info failed", ret);

    cJSON *root = cJSON_CreateObject();
    cJSON_AddBoolToObject(root, "ok", 1);
    cJSON_AddStringToObject(root, "isdrAid", used_aid);
    cJSON *arr = cJSON_CreateArray();
    for (struct es10c_profile_info_list *p = list; p != NULL; p = p->next) {
        cJSON *item = cJSON_CreateObject();
        cJSON_AddStringToObject(item, "iccid", p->iccid);
        cJSON_AddStringToObject(item, "isdpAid", p->isdpAid);
        cJSON_AddStringToObject(item, "state", state_to_str(p->profileState));
        cJSON_AddStringToObject(item, "profileClass", class_to_str(p->profileClass));
        cJSON_AddStringToObject(item, "nickname", p->profileNickname ? p->profileNickname : "");
        cJSON_AddStringToObject(item, "provider", p->serviceProviderName ? p->serviceProviderName : "");
        cJSON_AddStringToObject(item, "name", p->profileName ? p->profileName : "");
        cJSON_AddItemToArray(arr, item);
    }
    es10c_profile_info_list_free_all(list);
    cJSON_AddItemToObject(root, "profiles", arr);
    char *s = cJSON_PrintUnformatted(root);
    cJSON_Delete(root);
    return s;
}

char *simer_lpac_enable_profile(const char *reader_name, const char *isdr_aid_hex, const char *iccid, int refresh) {
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);
    int ret = es10c_enable_profile(&ctx, iccid, refresh ? 1 : 0);
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    if (ret < 0) return json_err("es10c_enable_profile failed", ret);
    simer_pcsc_reset_card(reader_name);
    cJSON *r = cJSON_CreateObject(); cJSON_AddBoolToObject(r, "ok", 1); cJSON_AddNumberToObject(r, "code", ret);
    char *s = cJSON_PrintUnformatted(r); cJSON_Delete(r); return s;
}

char *simer_lpac_disable_profile(const char *reader_name, const char *isdr_aid_hex, const char *iccid, int refresh) {
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);
    int ret = es10c_disable_profile(&ctx, iccid, refresh ? 1 : 0);
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    if (ret < 0) return json_err("es10c_disable_profile failed", ret);
    simer_pcsc_reset_card(reader_name);
    cJSON *r = cJSON_CreateObject(); cJSON_AddBoolToObject(r, "ok", 1); cJSON_AddNumberToObject(r, "code", ret);
    char *s = cJSON_PrintUnformatted(r); cJSON_Delete(r); return s;
}

char *simer_lpac_delete_profile(const char *reader_name, const char *isdr_aid_hex, const char *iccid) {
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);
    int ret = es10c_delete_profile(&ctx, iccid);
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    if (ret < 0) return json_err("es10c_delete_profile failed", ret);
    cJSON *r = cJSON_CreateObject(); cJSON_AddBoolToObject(r, "ok", 1); cJSON_AddNumberToObject(r, "code", ret);
    char *s = cJSON_PrintUnformatted(r); cJSON_Delete(r); return s;
}

char *simer_lpac_set_nickname(const char *reader_name, const char *isdr_aid_hex, const char *iccid, const char *nickname) {
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);
    int ret = es10c_set_nickname(&ctx, iccid, nickname ? nickname : "");
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    if (ret < 0) return json_err("es10c_set_nickname failed", ret);
    cJSON *r = cJSON_CreateObject(); cJSON_AddBoolToObject(r, "ok", 1); cJSON_AddNumberToObject(r, "code", ret);
    char *s = cJSON_PrintUnformatted(r); cJSON_Delete(r); return s;
}

char *simer_lpac_download_profile(const char *reader_name, const char *isdr_aid_hex,
                                  const char *smdp, const char *matching_id,
                                  const char *confirm_code, const char *imei) {
    if (!smdp || !*smdp) return json_err("SM-DP+ address is empty", -1);
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);

    const char *useMatch = (matching_id && matching_id[0]) ? matching_id : NULL;
    const char *useImei = (imei && imei[0]) ? imei : NULL;
    const char *useConfirm = (confirm_code && confirm_code[0]) ? confirm_code : NULL;

    ctx.http.server_address = smdp;
    const char *stage = "challenge";
    int ret = es10b_get_euicc_challenge_and_info(&ctx);
    if (ret >= 0) { stage = "initiate_auth"; ret = es9p_initiate_authentication(&ctx); }
    if (ret >= 0) { stage = "auth_server"; ret = es10b_authenticate_server(&ctx, useMatch, useImei); }
    if (ret >= 0) { stage = "auth_client"; ret = es9p_authenticate_client(&ctx); }
    if (ret >= 0) { stage = "prepare_download"; ret = es10b_prepare_download(&ctx, useConfirm); }
    if (ret >= 0) { stage = "get_bpp"; ret = es9p_get_bound_profile_package(&ctx); }

    struct es10b_load_bound_profile_package_result bppRes;
    memset(&bppRes, 0, sizeof(bppRes));
    if (ret >= 0) {
        stage = "load_bpp";
        ret = es10b_load_bound_profile_package(&ctx, &bppRes);
    }

    cJSON *root = cJSON_CreateObject();
    if (ret < 0) {
        cJSON_AddBoolToObject(root, "ok", 0);
        cJSON_AddNumberToObject(root, "code", ret);
        cJSON_AddStringToObject(root, "stage", stage);
        cJSON_AddStringToObject(root, "error", ctx.http.status.message[0] ? ctx.http.status.message : stage);
        cJSON_AddNumberToObject(root, "bppCommandId", (double)bppRes.bppCommandId);
        cJSON_AddNumberToObject(root, "errorReason", (double)bppRes.errorReason);
    } else {
        cJSON_AddBoolToObject(root, "ok", 1);
        cJSON_AddStringToObject(root, "iccid", bppRes.iccid ? bppRes.iccid : "");
        cJSON_AddNumberToObject(root, "seqNumber", (double)bppRes.seqNumber);
    }
    if (bppRes.iccid) free(bppRes.iccid);
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    char *s = cJSON_PrintUnformatted(root); cJSON_Delete(root); return s;
}

char *simer_lpac_list_notifications(const char *reader_name, const char *isdr_aid_hex) {
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);

    struct es10b_notification_metadata_list *list = NULL;
    int ret = es10b_list_notification(&ctx, &list);
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    if (ret < 0) return json_err("es10b_list_notification failed", ret);

    cJSON *root = cJSON_CreateObject();
    cJSON_AddBoolToObject(root, "ok", 1);
    cJSON *arr = cJSON_CreateArray();
    for (struct es10b_notification_metadata_list *n = list; n != NULL; n = n->next) {
        cJSON *item = cJSON_CreateObject();
        cJSON_AddNumberToObject(item, "seqNumber", (double)n->seqNumber);
        cJSON_AddStringToObject(item, "operation", op_to_str(n->profileManagementOperation));
        cJSON_AddStringToObject(item, "address", n->notificationAddress ? n->notificationAddress : "");
        cJSON_AddStringToObject(item, "iccid", n->iccid ? n->iccid : "");
        cJSON_AddItemToArray(arr, item);
    }
    es10b_notification_metadata_list_free_all(list);
    cJSON_AddItemToObject(root, "notifications", arr);
    char *s = cJSON_PrintUnformatted(root); cJSON_Delete(root); return s;
}

char *simer_lpac_process_notification(const char *reader_name, const char *isdr_aid_hex, int seq_number, int remove_after) {
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);

    struct es10b_pending_notification notif;
    memset(&notif, 0, sizeof(notif));
    int ret = es10b_retrieve_notifications_list(&ctx, &notif, (unsigned long)seq_number);
    if (ret < 0) {
        close_euicc_ctx(&ctx, &apdu_if, &http_if);
        return json_err("es10b_retrieve_notifications_list failed", ret);
    }

    ctx.http.server_address = notif.notificationAddress;
    ret = es9p_handle_notification(&ctx, notif.b64_PendingNotification);
    es10b_pending_notification_free(&notif);
    if (ret < 0) {
        char msg[256];
        _snprintf(msg, sizeof(msg), "%s", ctx.http.status.message[0] ? ctx.http.status.message : "es9p_handle_notification failed");
        close_euicc_ctx(&ctx, &apdu_if, &http_if);
        return json_err(msg, ret);
    }

    if (remove_after) {
        es10b_remove_notification_from_list(&ctx, (unsigned long)seq_number);
    }
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    cJSON *r = cJSON_CreateObject(); cJSON_AddBoolToObject(r, "ok", 1);
    char *s = cJSON_PrintUnformatted(r); cJSON_Delete(r); return s;
}

char *simer_lpac_remove_notification(const char *reader_name, const char *isdr_aid_hex, int seq_number) {
    struct euicc_apdu_interface apdu_if; struct euicc_http_interface http_if; struct euicc_ctx ctx;
    uint8_t aid_buf[16]; char used_aid[33] = {0};
    if (open_euicc_ctx(reader_name, isdr_aid_hex, &apdu_if, &http_if, &ctx, aid_buf, used_aid) < 0)
        return json_err("euicc_init failed", -1);
    int ret = es10b_remove_notification_from_list(&ctx, (unsigned long)seq_number);
    close_euicc_ctx(&ctx, &apdu_if, &http_if);
    if (ret < 0) return json_err("es10b_remove_notification_from_list failed", ret);
    cJSON *r = cJSON_CreateObject(); cJSON_AddBoolToObject(r, "ok", 1);
    char *s = cJSON_PrintUnformatted(r); cJSON_Delete(r); return s;
}
