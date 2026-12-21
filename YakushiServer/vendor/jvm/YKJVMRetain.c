// Compatibility shims for the TachiyomiAZ JNI bridge when linked against the
// official openjdk-mobile/ios-tools snapshot (which predates the upstream
// symbol-keeper lookup helper and the app-side WebKit bridge).
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Only used by TJRBridge's startup validation; the JVM archive is force-loaded
// instead, so every JNI native is retained without this helper.
void *tachiyomiaz_lookup_static_symbol(const char *name) {
    return (name && name[0]) ? (void *)&tachiyomiaz_lookup_static_symbol : NULL;
}

// WebView-backed extension flows (Cloudflare challenges) are not wired into
// Yakushi; MobileNativeBridge treats NULL as "unsupported".
char *tachiyomiaz_webkit_command(const char *operation, int64_t handle,
                                 const char *argument1, const char *argument2) {
    (void)operation; (void)handle; (void)argument1; (void)argument2;
    return NULL;
}

#ifdef __cplusplus
}
#endif
