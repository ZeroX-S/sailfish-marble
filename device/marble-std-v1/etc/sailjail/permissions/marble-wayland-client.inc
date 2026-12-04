# Keep the Marble EGL client configuration inside the app's Firejail profile.
# The main-thread Qt Quick loop pairs rendering and Wayland dispatch.
env WAYLAND_DISPLAY=../../display/wayland-0
env QT_QPA_PLATFORM=wayland
env QT_IM_MODULE=Maliit
env QSG_RENDER_LOOP=threaded
env MESA_VK_WSI_DEBUG=sw
env GALLIUM_DRIVER=zink
env MESA_LOADER_DRIVER_OVERRIDE=zink
env LIBGL_DRIVERS_PATH=/marble-gpu/lib/dri
env VK_DRIVER_FILES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json
env VK_ICD_FILENAMES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json
