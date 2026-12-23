/* Verify that the standard Linux system DMA heap allocates CPU-accessible memory. */
#include <fcntl.h>
#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

int main(void)
{
    struct dma_heap_allocation_data allocation = {
        .len = 4096,
        .fd_flags = O_RDWR | O_CLOEXEC,
    };
    struct dma_buf_sync sync = { .flags = DMA_BUF_SYNC_START | DMA_BUF_SYNC_RW };
    int heap = open("/dev/dma_heap/system", O_RDONLY | O_CLOEXEC);
    if (heap < 0) {
        perror("open system DMA heap");
        return 1;
    }
    if (ioctl(heap, DMA_HEAP_IOCTL_ALLOC, &allocation) < 0) {
        perror("allocate system DMA buffer");
        return 1;
    }
    close(heap);

    int buffer = allocation.fd;
    volatile unsigned char *bytes = mmap(NULL, allocation.len,
                                         PROT_READ | PROT_WRITE, MAP_SHARED, buffer, 0);
    if (bytes == MAP_FAILED || ioctl(buffer, DMA_BUF_IOCTL_SYNC, &sync) < 0) {
        perror("start CPU access to system DMA buffer");
        return 1;
    }
    bytes[0] = 0x35;
    bytes[allocation.len - 1] = 0xca;
    int matches = bytes[0] == 0x35 && bytes[allocation.len - 1] == 0xca;
    sync.flags = DMA_BUF_SYNC_END | DMA_BUF_SYNC_RW;
    if (ioctl(buffer, DMA_BUF_IOCTL_SYNC, &sync) < 0) {
        perror("end CPU access to system DMA buffer");
        return 1;
    }
    munmap((void *)bytes, allocation.len);
    close(buffer);

    if (!matches) {
        fputs("system DMA buffer readback mismatch\n", stderr);
        return 1;
    }
    puts("marble_mainline_dma_heap=ready|heap=system|bytes=4096|cpu_sync=verified");
    return 0;
}
