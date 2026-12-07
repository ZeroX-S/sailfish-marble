/* Run through Sailjail as the regular Sailfish user. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int check_marble_environment(void)
{
    static const struct {
        const char *name;
        const char *value;
    } settings[] = {
        {"SOUP_FORCE_HTTP1", "1"},
        {"MESA_VK_WSI_DEBUG", "sw"},
        {"GALLIUM_DRIVER", "zink"},
        {"MESA_LOADER_DRIVER_OVERRIDE", "zink"},
        {"LIBGL_DRIVERS_PATH", "/marble-gpu/lib/dri"},
        {"VK_DRIVER_FILES", "/marble-gpu/share/vulkan/icd.d/marble-freedreno.json"},
        {"VK_ICD_FILENAMES", "/marble-gpu/share/vulkan/icd.d/marble-freedreno.json"},
        {"QSG_RENDER_LOOP", "threaded"},
        {"QT_QPA_GENERIC_PLUGINS", "marblecoveralpha"},
    };
    for (size_t i = 0; i < sizeof(settings) / sizeof(settings[0]); ++i) {
        const char *value = getenv(settings[i].name);
        if (!value || strcmp(value, settings[i].value) != 0) {
            fprintf(stderr, "Unexpected %s in the Sailjail sandbox\n", settings[i].name);
            return 1;
        }
    }
    puts("marble_v8_sailjail_environment=pass|stock-Base.permission|http1=1|graphics=8");
    return 0;
}

int main(int argc, char **argv)
{
    FILE *status = fopen("/proc/self/status", "r");
    char line[256];
    int seccomp = -1;
    int no_new_privs = -1;

    if (!status)
        return 1;
    while (fgets(line, sizeof(line), status)) {
        if (sscanf(line, "Seccomp: %d", &seccomp) == 1)
            continue;
        (void)sscanf(line, "NoNewPrivs: %d", &no_new_privs);
    }
    fclose(status);
    printf("marble_sailjail=uid=%lu|seccomp=%d|no_new_privs=%d\n",
           (unsigned long)getuid(), seccomp, no_new_privs);
    if (getuid() != 100000 || seccomp != 2 || no_new_privs != 1)
        return 1;
    if (argc == 2 && strcmp(argv[1], "--check-env") == 0)
        return check_marble_environment();
    return argc != 1;
}
