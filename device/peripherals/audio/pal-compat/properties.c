#include <cutils/properties.h>

#include <ctype.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

static bool env_key(const char *key, char *name, size_t capacity)
{
    const char prefix[] = "MARBLE_PAL_PROPERTY_";
    if (!key || strlen(key) + sizeof(prefix) > capacity)
        return false;
    memcpy(name, prefix, sizeof(prefix) - 1);
    size_t index = sizeof(prefix) - 1;
    while (*key) {
        unsigned char c = (unsigned char)*key++;
        if (!isalnum(c) && c != '_' && c != '.')
            return false;
        name[index++] = c == '.' ? '_' : (char)toupper(c);
    }
    name[index] = '\0';
    return true;
}

int property_get(const char *key, char *buffer, const char *fallback)
{
    char name[160];
    const char *value = env_key(key, name, sizeof(name)) ? getenv(name) : NULL;
    if (!value)
        value = fallback ? fallback : "";
    strlcpy(buffer, value, PROPERTY_VALUE_MAX);
    return (int)strlen(buffer);
}

int property_set(const char *key, const char *value)
{
    char name[160];
    if (!env_key(key, name, sizeof(name)) || !value || strlen(value) >= PROPERTY_VALUE_MAX)
        return -1;
    return setenv(name, value, 1);
}

int32_t property_get_int32(const char *key, int32_t fallback)
{
    char value[PROPERTY_VALUE_MAX];
    if (!property_get(key, value, NULL))
        return fallback;
    char *end;
    errno = 0;
    long parsed = strtol(value, &end, 0);
    if (errno || *end || parsed < INT32_MIN || parsed > INT32_MAX)
        return fallback;
    return (int32_t)parsed;
}

bool property_get_bool(const char *key, bool fallback)
{
    char value[PROPERTY_VALUE_MAX];
    if (!property_get(key, value, NULL))
        return fallback;
    if (!strcasecmp(value, "true") || !strcmp(value, "1") || !strcasecmp(value, "yes") ||
        !strcasecmp(value, "on"))
        return true;
    if (!strcasecmp(value, "false") || !strcmp(value, "0") || !strcasecmp(value, "no") ||
        !strcasecmp(value, "off"))
        return false;
    return fallback;
}
