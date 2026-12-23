#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <vulkan/vulkan.h>

#define CHECK_VK(call) do { \
    VkResult vk_result = (call); \
    if (vk_result != VK_SUCCESS) { \
        fprintf(stderr, "marble_vulkan=blocked|step=%s|status=%d\n", #call, vk_result); \
        goto done; \
    } \
} while (0)

int main(void)
{
    const uint32_t pattern = UINT32_C(0x11223344);
    enum { word_count = 16, buffer_size = word_count * sizeof(uint32_t) };
    VkInstance instance = VK_NULL_HANDLE;
    VkDevice device = VK_NULL_HANDLE;
    VkBuffer buffer = VK_NULL_HANDLE;
    VkDeviceMemory memory = VK_NULL_HANDLE;
    VkCommandPool pool = VK_NULL_HANDLE;
    VkFence fence = VK_NULL_HANDLE;
    int status = 1;

    VkInstanceCreateInfo instance_info = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO };
    CHECK_VK(vkCreateInstance(&instance_info, NULL, &instance));
    VkPhysicalDevice devices[16] = {0};
    uint32_t device_count = sizeof(devices) / sizeof(devices[0]);
    CHECK_VK(vkEnumeratePhysicalDevices(instance, &device_count, devices));
    VkPhysicalDevice gpu = VK_NULL_HANDLE;
    VkPhysicalDeviceProperties gpu_properties;
    for (uint32_t i = 0; i < device_count; i++) {
        vkGetPhysicalDeviceProperties(devices[i], &gpu_properties);
        if (gpu_properties.vendorID == 0x5143 && gpu_properties.deviceType != VK_PHYSICAL_DEVICE_TYPE_CPU &&
            strstr(gpu_properties.deviceName, "Adreno")) {
            gpu = devices[i];
            break;
        }
    }
    if (!gpu) {
        fprintf(stderr, "marble_vulkan=blocked|step=adreno-device-selection\n");
        goto done;
    }

    VkQueueFamilyProperties queues[16];
    uint32_t queue_count = sizeof(queues) / sizeof(queues[0]);
    vkGetPhysicalDeviceQueueFamilyProperties(gpu, &queue_count, queues);
    uint32_t family = 0;
    while (family < queue_count && !(queues[family].queueFlags & VK_QUEUE_GRAPHICS_BIT))
        family++;
    if (family == queue_count) {
        fprintf(stderr, "marble_vulkan=blocked|step=graphics-queue\n");
        goto done;
    }
    float priority = 1.0f;
    VkDeviceQueueCreateInfo queue_info = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .queueFamilyIndex = family, .queueCount = 1, .pQueuePriorities = &priority,
    };
    VkDeviceCreateInfo device_info = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
        .queueCreateInfoCount = 1, .pQueueCreateInfos = &queue_info,
    };
    CHECK_VK(vkCreateDevice(gpu, &device_info, NULL, &device));
    VkQueue queue;
    vkGetDeviceQueue(device, family, 0, &queue);

    VkBufferCreateInfo buffer_info = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
        .size = buffer_size, .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT,
        .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
    };
    CHECK_VK(vkCreateBuffer(device, &buffer_info, NULL, &buffer));
    VkMemoryRequirements requirements;
    VkPhysicalDeviceMemoryProperties memory_types;
    vkGetBufferMemoryRequirements(device, buffer, &requirements);
    vkGetPhysicalDeviceMemoryProperties(gpu, &memory_types);
    const VkMemoryPropertyFlags required = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
    uint32_t memory_type = 0;
    for (; memory_type < memory_types.memoryTypeCount; memory_type++) {
        if ((requirements.memoryTypeBits & (UINT32_C(1) << memory_type)) &&
            (memory_types.memoryTypes[memory_type].propertyFlags & required) == required)
            break;
    }
    if (memory_type == memory_types.memoryTypeCount) {
        fprintf(stderr, "marble_vulkan=blocked|step=coherent-readback-memory\n");
        goto done;
    }
    VkMemoryAllocateInfo allocation = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .allocationSize = requirements.size, .memoryTypeIndex = memory_type,
    };
    CHECK_VK(vkAllocateMemory(device, &allocation, NULL, &memory));
    CHECK_VK(vkBindBufferMemory(device, buffer, memory, 0));
    VkCommandPoolCreateInfo pool_info = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .queueFamilyIndex = family,
    };
    CHECK_VK(vkCreateCommandPool(device, &pool_info, NULL, &pool));
    VkCommandBufferAllocateInfo command_info = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .commandPool = pool, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 1,
    };
    VkCommandBuffer command;
    CHECK_VK(vkAllocateCommandBuffers(device, &command_info, &command));
    VkCommandBufferBeginInfo begin = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
    CHECK_VK(vkBeginCommandBuffer(command, &begin));
    vkCmdFillBuffer(command, buffer, 0, buffer_size, pattern);
    VkMemoryBarrier barrier = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER,
        .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT, .dstAccessMask = VK_ACCESS_HOST_READ_BIT,
    };
    vkCmdPipelineBarrier(command, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT,
                         0, 1, &barrier, 0, NULL, 0, NULL);
    CHECK_VK(vkEndCommandBuffer(command));
    VkFenceCreateInfo fence_info = { .sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO };
    CHECK_VK(vkCreateFence(device, &fence_info, NULL, &fence));
    VkSubmitInfo submit = {
        .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &command,
    };
    CHECK_VK(vkQueueSubmit(queue, 1, &submit, fence));
    VkResult waited = vkWaitForFences(device, 1, &fence, VK_TRUE, UINT64_C(3000000000));
    if (waited != VK_SUCCESS) {
        fprintf(stderr, "marble_vulkan=blocked|step=queue-completion|status=%d\n", waited);
        return status;
    }
    void *mapping;
    CHECK_VK(vkMapMemory(device, memory, 0, buffer_size, 0, &mapping));
    const uint32_t *values = mapping;
    uint32_t validated = 0;
    for (; validated < word_count && values[validated] == pattern; validated++) ;
    vkUnmapMemory(device, memory);
    if (validated == word_count) {
        printf("marble_vulkan=ready|renderer=%s|vendor=%04x|device=%04x|gpu_fill_words=%u\n",
               gpu_properties.deviceName, gpu_properties.vendorID, gpu_properties.deviceID, validated);
        status = 0;
    } else {
        fprintf(stderr, "marble_vulkan=blocked|step=readback|matching_words=%u\n", validated);
    }
done:
    if (fence) vkDestroyFence(device, fence, NULL);
    if (pool) vkDestroyCommandPool(device, pool, NULL);
    if (buffer) vkDestroyBuffer(device, buffer, NULL);
    if (memory) vkFreeMemory(device, memory, NULL);
    if (device) vkDestroyDevice(device, NULL);
    if (instance) vkDestroyInstance(instance, NULL);
    return status;
}
