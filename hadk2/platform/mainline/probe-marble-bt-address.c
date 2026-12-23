/* Validate stock Bluetooth address inputs without printing or writing them. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum {
    BDADDR_LENGTH = 6,
    INPUT_LIMIT = 1024,
    VENDOR_BDADDR_ITEM = 1,
};

static int hex_digit(unsigned char value)
{
    if (value >= '0' && value <= '9')
        return value - '0';
    if (value >= 'a' && value <= 'f')
        return value - 'a' + 10;
    if (value >= 'A' && value <= 'F')
        return value - 'A' + 10;
    return -1;
}

static const char *placeholder(const uint8_t address[BDADDR_LENGTH])
{
    static const uint8_t zero[BDADDR_LENGTH] = {0};
    static const uint8_t ones[BDADDR_LENGTH] = {255, 255, 255, 255, 255, 255};
    static const uint8_t qca_default[BDADDR_LENGTH] = {0, 0, 0, 0, 0x5a, 0xad};
    static const uint8_t android_masked[BDADDR_LENGTH] = {2, 0, 0, 0, 0, 0};

    if (!memcmp(address, zero, BDADDR_LENGTH))
        return "zero";
    if (!memcmp(address, ones, BDADDR_LENGTH))
        return "broadcast";
    if (!memcmp(address, qca_default, BDADDR_LENGTH))
        return "qca-firmware-default";
    if (!memcmp(address, android_masked, BDADDR_LENGTH))
        return "android-masked";
    return NULL;
}

static int report(const char *source, const char *result, const char *reason)
{
    printf("marble_bluetooth_address=%s|source=%s|reason=%s\n", result, source, reason);
    return !strcmp(result, "candidate") ? EXIT_SUCCESS : EXIT_FAILURE;
}

static int check_text(const uint8_t *input, size_t length)
{
    const char *source = "text";
    uint8_t address[BDADDR_LENGTH];
    if (length && input[length - 1] == '\n') {
        --length;
        if (length && input[length - 1] == '\r')
            --length;
    }
    if (length != 17)
        return report(source, "rejected", "malformed-address");

    for (size_t i = 0; i < BDADDR_LENGTH; ++i) {
        size_t start = i * 3;
        int high = hex_digit(input[start]);
        int low = hex_digit(input[start + 1]);
        if (high < 0 || low < 0 || (i < BDADDR_LENGTH - 1 && input[start + 2] != ':'))
            return report(source, "rejected", "malformed-address");
        address[i] = (uint8_t)(high * 16 + low);
    }

    const char *reason = placeholder(address);
    if (reason)
        return report(source, "rejected", reason);
    if (address[0] & 1)
        return report(source, "rejected", "group-address");
    return report(source, "candidate", "format-only");
}

static int check_vendor_nv(const uint8_t *input, size_t length)
{
    const char *source = "vendor-nv";
    const uint8_t *address = NULL;
    uint8_t provisioned = 0;

    /* The verified stock libbtnv reads records with a three-byte header:
     * item ID, provisioning flag, payload length. Its random-address test
     * returns true for item 1 if that record's flag is zero.
     */
    while (length) {
        if (length < 3 || input[2] > length - 3)
            return report(source, "rejected", "truncated-nv-record");
        size_t record_length = input[2];
        if (input[0] == VENDOR_BDADDR_ITEM) {
            if (address)
                return report(source, "rejected", "duplicate-address-item");
            if (record_length != BDADDR_LENGTH)
                return report(source, "rejected", "wrong-address-item-length");
            provisioned = input[1];
            address = input + 3;
        }
        input += 3 + record_length;
        length -= 3 + record_length;
    }
    if (!address)
        return report(source, "rejected", "no-address-item");
    if (!provisioned)
        return report(source, "rejected", "vendor-generated-address");

    /* This format audit does not select the byte order for provisioning. */
    uint8_t reversed[BDADDR_LENGTH];
    for (size_t i = 0; i < BDADDR_LENGTH; ++i)
        reversed[i] = address[BDADDR_LENGTH - 1 - i];
    const char *reason = placeholder(address);
    if (!reason)
        reason = placeholder(reversed);
    if (reason)
        return report(source, "rejected", reason);
    return report(source, "candidate", "stock-nonrandom-item");
}

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "--text") && strcmp(argv[1], "--vendor-nv"))) {
        fprintf(stderr, "usage: %s --text|--vendor-nv < verified-input\n", argv[0]);
        return 2;
    }

    int text_mode = !strcmp(argv[1], "--text");
    const char *source = text_mode ? "text" : "vendor-nv";
    uint8_t input[INPUT_LIMIT + 1];
    size_t length = fread(input, 1, sizeof(input), stdin);
    if (ferror(stdin) || length > INPUT_LIMIT)
        return report(source, "rejected", "invalid-input-size-or-read");
    if (text_mode)
        return check_text(input, length);
    return check_vendor_nv(input, length);
}
