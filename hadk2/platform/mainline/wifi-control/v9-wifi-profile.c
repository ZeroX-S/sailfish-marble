// SPDX-License-Identifier: GPL-2.0-only
#define _POSIX_C_SOURCE 200809L

#include <ctype.h>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int hex(unsigned char c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    c = tolower(c);
    return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

static int decode(const char *text, unsigned char *output, size_t size)
{
    if (strlen(text) != 2 * size)
        return 0;
    for (size_t i = 0; i < size; i++) {
        int upper = hex(text[2 * i]);
        int lower = hex(text[2 * i + 1]);
        if (upper < 0 || lower < 0)
            return 0;
        output[i] = (upper << 4) | lower;
    }
    return 1;
}

static size_t unescape(char *text)
{
    char *output = text;
    for (const char *input = text; *input; input++) {
        char value = *input;
        if (value == '\\') {
            switch (*++input) {
            case 's': value = ' '; break;
            case 'n': value = '\n'; break;
            case 't': value = '\t'; break;
            case 'r': value = '\r'; break;
            case '\\': break;
            default: return 0;
            }
        }
        *output++ = value;
    }
    *output = '\0';
    return output - text;
}

int main(int argc, char **argv)
{
    if (argc != 2)
        return 2;
    FILE *settings = fopen(argv[1], "r");
    if (!settings)
        return 2;
    char *line = NULL;
    size_t capacity = 0;
    char ssid[65] = "", passphrase[256] = "";
    int favorite = 0, autoconnect = 0;
    while (getline(&line, &capacity, settings) >= 0) {
        line[strcspn(line, "\r\n")] = '\0';
        if (!strncmp(line, "SSID=", 5) && strlen(line + 5) < sizeof(ssid))
            strcpy(ssid, line + 5);
        if (!strncmp(line, "Passphrase=", 11) && strlen(line + 11) < sizeof(passphrase))
            strcpy(passphrase, line + 11);
        favorite |= !strcmp(line, "Favorite=true");
        autoconnect |= !strcmp(line, "AutoConnect=true");
    }
    free(line);
    const int read_failed = ferror(settings);
    fclose(settings);

    size_t length = strlen(ssid);
    unsigned char name[32], key[32];
    int valid = !read_failed && favorite && autoconnect && length >= 2 &&
                decode(ssid, name, length / 2);
    if (valid && !decode(passphrase, key, sizeof(key))) {
        size_t password_size = unescape(passphrase);
        valid = password_size >= 8 && password_size <= 63 &&
            PKCS5_PBKDF2_HMAC_SHA1(passphrase, password_size, name, length / 2, 4096,
                                  sizeof(key), key);
    }
    OPENSSL_cleanse(passphrase, sizeof(passphrase));
    if (!valid)
        return 1;

    printf("network={\n\tssid=%s\n\tpsk=", ssid);
    for (size_t i = 0; i < sizeof(key); i++)
        printf("%02x", key[i]);
    printf("\n\tkey_mgmt=WPA-PSK\n}\n");
    OPENSSL_cleanse(key, sizeof(key));
    return fflush(stdout) || ferror(stdout) ? 2 : 0;
}
