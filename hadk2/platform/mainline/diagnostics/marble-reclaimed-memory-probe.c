// SPDX-License-Identifier: GPL-2.0-only
/* Temporary RAM-boot acceptance probe. It never maps unallocated memory. */
#include <linux/gfp.h>
#include <linux/init.h>
#include <linux/mm.h>
#include <linux/module.h>
#include <linux/sched.h>
#include <linux/slab.h>
#include <asm/io.h>

#define BLOCK_ORDER 4
#define MAX_BYTES (1152UL << 20)

static unsigned long verified_bytes;
static unsigned long oem_vm_bytes;
static unsigned long mte_bytes;
static unsigned int data_errors;
module_param(verified_bytes, ulong, 0444);
module_param(oem_vm_bytes, ulong, 0444);
module_param(mte_bytes, ulong, 0444);
module_param(data_errors, uint, 0444);

static int __init reclaimed_memory_probe_init(void)
{
    const unsigned long block_bytes = PAGE_SIZE << BLOCK_ORDER;
    const unsigned long limit = MAX_BYTES / block_bytes;
    const gfp_t flags = GFP_KERNEL | GFP_DMA32 | __GFP_NOMEMALLOC |
                        __GFP_NOWARN | __GFP_NORETRY;
    unsigned long *blocks, count = 0;
    bool ready;

    blocks = kcalloc(limit, sizeof(*blocks), GFP_KERNEL);
    if (!blocks)
        return -ENOMEM;

    while (count < limit) {
        unsigned long address = __get_free_pages(flags, BLOCK_ORDER);
        phys_addr_t physical;
        volatile u64 *words;
        unsigned long i;

        if (!address)
            break;
        blocks[count++] = address;
        physical = virt_to_phys((void *)address);
        if (physical + block_bytes > (1ULL << 32)) {
            data_errors++;
            break;
        }
        words = (volatile u64 *)address;
        for (i = 0; i < block_bytes / sizeof(*words); ++i)
            words[i] = 0x3141592653589793ULL ^ (u64)physical ^ i;
        for (i = 0; i < block_bytes / sizeof(*words); ++i) {
            if (words[i] != (0x3141592653589793ULL ^ (u64)physical ^ i)) {
                data_errors++;
                break;
            }
        }
        if (data_errors)
            break;
        verified_bytes += block_bytes;
        if (physical >= 0xbb000000ULL && physical + block_bytes <= 0xc0000000ULL)
            oem_vm_bytes += block_bytes;
        if (physical >= 0xc0000000ULL && physical + block_bytes <= 0xe0000000ULL)
            mte_bytes += block_bytes;
        if (oem_vm_bytes && mte_bytes)
            break;
        cond_resched();
    }

    while (count)
        free_pages(blocks[--count], BLOCK_ORDER);
    kfree(blocks);
    ready = !data_errors && oem_vm_bytes && mte_bytes;
    pr_info("marble_reclaimed_memory=%s|verified_bytes=%lu|oem_vm_bytes=%lu|mte_bytes=%lu|data_errors=%u|allocations=released\n",
            ready ? "ready" : "blocked", verified_bytes, oem_vm_bytes,
            mte_bytes, data_errors);
    return ready ? 0 : -EAGAIN;
}

static void __exit reclaimed_memory_probe_exit(void)
{
    pr_info("marble_reclaimed_memory=removed\n");
}

module_init(reclaimed_memory_probe_init);
module_exit(reclaimed_memory_probe_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Bounded allocator-owned DMA32 RAM acceptance probe for Marble");
