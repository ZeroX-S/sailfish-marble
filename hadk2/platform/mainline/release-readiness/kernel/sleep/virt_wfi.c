// SPDX-License-Identifier: GPL-2.0-only
// Test-only WFI for ARM virt. No time injection or simulated wake signals.
#include <linux/cpuidle.h>
#include <linux/module.h>
#include <linux/of.h>
#include <asm/barrier.h>
#include <asm/cpuidle.h>
#include <asm/cpufeature.h>
#include <asm/sysreg.h>

static int virt_wait(struct cpuidle_device *dev, struct cpuidle_driver *drv,
                     int index)
{
    struct arm_cpuidle_irq_context ctx;

    arm_cpuidle_save_irq_context(&ctx);
    dsb(sy);
    wfi();
    arm_cpuidle_restore_irq_context(&ctx);
    return index;
}

static struct cpuidle_driver virt_wfi = {
    .name = "marble_virt_wfi",
    .owner = THIS_MODULE,
    .safe_state_index = 0,
    .state_count = 2,
    .states = {
        { .name = "WFI", .desc = "ARM virt WFI",
          .exit_latency = 1, .target_residency = 1, .enter = virt_wait },
        { .name = "WFI-idle", .desc = "ARM virt WFI for suspend",
          .exit_latency = 2, .target_residency = 2, .enter = virt_wait,
          .enter_s2idle = virt_wait },
    },
};
static int __init virt_wfi_start(void)
{
    struct device_node *chosen;
    const char *args;
    bool lab;

    if (!of_root || !of_device_is_compatible(of_root, "linux,dummy-virt") ||
        of_device_is_compatible(of_root, "xiaomi,marble") || cpuidle_get_driver())
        return -ENODEV;
    chosen = of_find_node_by_path("/chosen");
    if (!chosen)
        return -ENODEV;
    lab = !of_property_read_string(chosen, "bootargs", &args) &&
          strstr(args, "marble_sleep_virt=1");
    of_node_put(chosen);
    if (!lab)
        return -EPERM;
    return cpuidle_register(&virt_wfi, NULL);
}
static void __exit virt_wfi_end(void)
{
    cpuidle_unregister(&virt_wfi);
}
module_init(virt_wfi_start);
module_exit(virt_wfi_end);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("ARM virt only suspend-to-idle WFI fixture");
