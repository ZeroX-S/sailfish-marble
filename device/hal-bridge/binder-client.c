#include <gbinder.h>
#include <stddef.h>
#include <string.h>

int marble_registry_main(int argc, char **argv);

int main(int argc, char **argv)
{
    if (argc != 3 || strcmp(argv[1], "--check") != 0)
        return marble_registry_main(argc, argv);

    GBinderServiceManager *manager = gbinder_servicemanager_new2(argv[2], "hidl", "hidl");
    if (!manager)
        return 1;
    int status = -1;
    GBinderRemoteObject *hci = gbinder_servicemanager_get_service_sync(manager,
        "android.hardware.bluetooth@1.0::IBluetoothHci/default", &status);
    int ready = (hci && status == GBINDER_STATUS_OK);
    gbinder_servicemanager_unref(manager);
    return !ready;
}
