// Standalone JVM smoke test (uploaded to /var/jb/usr/bin and run over SSH).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "TJRBridge.h"

int main(int argc, char **argv) {
    if (argc < 4) { fprintf(stderr, "usage: jvmtest <java_bundle> <classpath> <home>\n"); return 64; }
    const char *java_home = argv[1];
    const char *classpath = argv[2];
    const char *home = argv[3];
    const char *root = argv[4] ? argv[4] : "";
    char boot[1024], uh[1024], ud[1024], tmp[1024], errfile[1024];
    snprintf(boot, sizeof boot, "-Xbootclasspath/a:%s/tachiaz-mobile-shims.jar", root);
    snprintf(uh, sizeof uh, "-Duser.home=%s", home);
    snprintf(ud, sizeof ud, "-Duser.dir=%s", home);
    snprintf(tmp, sizeof tmp, "-Djava.io.tmpdir=%s", home);
    snprintf(errfile, sizeof errfile, "-XX:ErrorFile=%s/hs_err_pid%%p.log", home);
    const char *options[] = { boot, uh, ud, tmp, errfile };
    int option_count = 5;
    if (argc > 5 && strcmp(argv[5], "noboot") == 0) {
        // Skip -Xbootclasspath/a (option list without boot)
        options[0] = uh; options[1] = ud; options[2] = tmp; options[3] = errfile;
        option_count = 4;
    }
    char *error = NULL;
    fprintf(stderr, "creating VM (java_home=%s)\n", java_home);
    fflush(stderr);
    TJRRuntime *runtime = tjr_runtime_create(java_home, root, classpath, options, option_count, &error);
    if (!runtime) {
        fprintf(stderr, "create failed: %s\n", error ? error : "(no message)");
        return 1;
    }
    fprintf(stderr, "VM created\n");
    char *response = NULL;
    char *message = NULL;
    TJRStatus status = tjr_runtime_dispatch(runtime, "{\"operation\":\"ping\"}", &response, &message);
    fprintf(stderr, "ping status=%d response=%s message=%s\n", (int)status,
            response ? response : "(null)", message ? message : "(null)");
    // Remaining arguments are JSON request files, dispatched in order.
    for (int index = 6; index < argc; index++) {
        FILE *file = fopen(argv[index], "rb");
        if (!file) { fprintf(stderr, "cannot open %s\n", argv[index]); continue; }
        fseek(file, 0, SEEK_END);
        long length = ftell(file);
        fseek(file, 0, SEEK_SET);
        char *json = (char *)malloc((size_t)length + 1);
        if (!json) { fclose(file); continue; }
        size_t read_bytes = fread(json, 1, (size_t)length, file);
        json[read_bytes] = '\0';
        fclose(file);
        char *out = NULL;
        char *err = NULL;
        TJRStatus code = tjr_runtime_dispatch(runtime, json, &out, &err);
        fprintf(stderr, "\n=== %s (status %d) ===\n%s\n%s\n", argv[index], (int)code,
                out ? out : "(null)", err ? err : "");
        free(json);
    }
    return 0;
}
