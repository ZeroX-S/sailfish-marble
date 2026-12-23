#pragma once
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#define PROPERTY_VALUE_MAX 92
int property_get(const char *key, char *buffer, const char *fallback);
int property_set(const char *key, const char *value);
int32_t property_get_int32(const char *key, int32_t fallback);
bool property_get_bool(const char *key, bool fallback);
#ifdef __cplusplus
}
#endif
