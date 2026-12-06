// SPDX-License-Identifier: GPL-2.0
/* Real ALSA control device for module-alsa-card. Audio PCMs come from UCM. */
#include <linux/module.h>
#include <linux/platform_device.h>
#include <sound/core.h>

static struct snd_card *fixture_card;
static struct platform_device *fixture_device;

static int __init fixture_init(void)
{
    struct snd_card *card;
    int error;

    fixture_device = platform_device_register_simple("marble-audio-fixture", -1, NULL, 0);
    if (IS_ERR(fixture_device))
        return PTR_ERR(fixture_device);
    error = snd_card_new(&fixture_device->dev, -1, "MarbleFixture", THIS_MODULE, 0, &card);
    if (error)
        goto failed;
    strscpy(card->driver, "ukee-mtp-snd-ca", sizeof(card->driver));
    strscpy(card->shortname, "ukee-mtp-snd-card", sizeof(card->shortname));
    strscpy(card->longname, "ukee-mtp-snd-card", sizeof(card->longname));
    error = snd_card_register(card);
    if (error) {
        snd_card_free(card);
        goto failed;
    }
    fixture_card = card;
    return 0;
failed:
    platform_device_unregister(fixture_device);
    return error;
}

static void __exit fixture_exit(void)
{
    snd_card_free(fixture_card);
    platform_device_unregister(fixture_device);
}

module_init(fixture_init);
module_exit(fixture_exit);
MODULE_LICENSE("GPL");
