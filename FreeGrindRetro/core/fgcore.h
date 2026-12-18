// Free Grind Retro core: C interface over the grindr crate (see src/lib.rs).
// Every char* returned must be released with fg_free.
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*FgEventCallback)(const char *eventType, const char *json, void *ctx);

int32_t fg_init(const char *dir);
char *fg_sign_in_email(const char *email, const char *password, const char *geohash);
char *fg_sign_in_third_party(const char *provider, const char *token, const char *geohash);
void fg_sign_out(void);
char *fg_profile_id(void);
char *fg_request(const char *method, const char *path, const char *bodyJson);
char *fg_upload(const char *method, const char *path, const char *contentType,
                const uint8_t *data, size_t len, int32_t sign);
uint8_t *fg_fetch_media(const char *url, int32_t video, size_t *outLen);
void fg_free_bytes(uint8_t *ptr, size_t len);
void fg_free(char *ptr);
void fg_ws_start(FgEventCallback cb, void *ctx);
int32_t fg_ws_send(const char *commandType, const char *refId, const char *payloadJson);
void fg_set_active(int32_t active);
char *fg_version(void);

#ifdef __cplusplus
}
#endif
