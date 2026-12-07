#!/usr/bin/env python3
"""Stage only named Marble production payloads and record their RPM owners."""
import hashlib
import os
from pathlib import Path
import shutil
import sys

project = Path(__file__).resolve().parents[2]
builds = project / "work/builds"
out = Path(sys.argv[1]).resolve()
kernel = "5.10.245-gki-g992742f9cdcc"
units = "usr/lib/systemd/system"
std = "proper-v1/marble-std-v1"
hard = "marble-hardening-v1"
config = "droid-config-marble"
usb = "adaptation-marble-usb-moded"
kmods = "droid-hal-marble-kernel-modules"
owners = {}
sources = {}
changes = []


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def bundle(name, subtree="payload"):
    return builds / name / subtree


def src(name):
    return project / name


def adapt(name):
    return f"adaptation-marble-{name}"


def vendor_path(path):
    if path == "etc/systemd/user/lipstick.service.d/90-marble.conf":
        # This board-specific drop-in belongs in the local systemd override path.
        return path
    if path.startswith(("etc/modprobe.d/", "etc/udev/rules.d/")):
        # Sailfish's kmod and udev use /lib on this non-usrmerged root.
        return "lib/" + path.removeprefix("etc/")
    for prefix in ("systemd/", "modules-load.d/", "sysctl.d/"):
        if path.startswith(f"etc/{prefix}"):
            return "usr/lib/" + path.removeprefix("etc/")
    return path


def add(package, source, target, replace=False, content=None):
    target = vendor_path(target)
    if target.startswith(("usr/lib64/libEGL", "usr/lib64/libGLESv2")):
        raise ValueError(f"Protected Mesa path: {target}")
    if any(part in target.lower() for part in (
        "silisili", "viewfinder-v1", "viewfinder-v2", "vpu20", "ssh_host_",
        "approved-backup", "wlan_mac.bin", "marble-volte-trial",
    )):
        raise ValueError(f"Excluded path: {target}")
    destination = out / "payload" / package / target
    if target in owners and (not replace or owners[target] != package):
        raise ValueError(f"Overlapping ownership: {target}, {owners[target]}, {package}")
    owners[target] = package
    destination.parent.mkdir(parents=True, exist_ok=True)
    if replace and (destination.exists() or destination.is_symlink()):
        destination.unlink()
    if isinstance(source, Path):
        if source.is_symlink():
            link = os.readlink(source)
            destination.symlink_to(link)
            fingerprint = f"symlink:{link}"
        else:
            fingerprint = digest(source)
            shutil.copy2(source, destination)
        sources[str(source.relative_to(project))] = fingerprint
        origin = str(source.relative_to(project))
    elif source is not None:
        destination.symlink_to(source)
        origin = f"symlink:{source}"
    else:
        destination.write_text(content)
        origin = "generated"
    changes.append((target, package, origin))
    return destination


def edit(path, old, new):
    data = path.read_text()
    if old not in data:
        raise ValueError(f"Missing pinned source text in {path}: {old!r}")
    path.write_text(data.replace(old, new))


def tree(package, source, target, choose=None, replace=False):
    for path in sorted(source.rglob("*")):
        if path.is_dir() and not path.is_symlink():
            continue
        relative = path.relative_to(source).as_posix()
        if choose is None or choose(relative):
            add(package, path, f"{target}/{relative}" if target else relative, replace=replace)


def files(package, base, names, target):
    for name in names.split():
        add(package, base / name, f"{target}/{name}")


def listed_payload(package, name, manifest, replace=False):
    base = bundle(name)
    for target in (base.parent / manifest).read_text().splitlines():
        add(package, base / target, target, replace=replace)


def checksum_tree(folder):
    manifest = folder / "SHA256SUMS"
    manifest.write_text("".join(
        f"{digest(path)}  {path.relative_to(folder).as_posix()}\n"
        for path in sorted(folder.rglob("*"))
        if path.is_file() and path.name != "SHA256SUMS"
    ))


for path in sorted(bundle(std).rglob("*")):
    if path.is_dir() and not path.is_symlink():
        continue
    relative = path.relative_to(bundle(std)).as_posix()
    if relative.endswith("/wlan_mac.bin") or relative in {
        "etc/profiled/90-marble-haptics.ini",
        "etc/systemd/system/usb-moded.service.d/90-marble-ecm.conf",
        "etc/connman/firewall.d/90-marble-usb0.conf",
    }:
        continue
    if relative.startswith(("lib/modules/", "etc/modules-load.d/", "etc/modprobe.d/")):
        package = kmods
    elif any(key in relative for key in ("marble-usb-ecm", "marble-dropbearmulti", "marble-busybox")):
        package = usb
    elif relative.startswith(("marble-gpu/", "marble-direct-qt/", "etc/ld.so.conf.d/", "etc/systemd/user/lipstick", "etc/sailjail/")):
        package = adapt("graphics")
    elif any(key in relative for key in ("ffmemless", "/ngfd", "90-marble-haptics")):
        package = adapt("haptics")
    else:
        package = config
    if relative == "usr/lib64/ngf/libngfd_ffmemless.so":
        relative = "usr/lib64/marble-ngf/libngfd_ffmemless.so"
    if relative == "usr/local/libexec/marble-busybox":
        add(usb, path, "usr/local/libexec/marble-busybox.d/busybox").chmod(0o755)
        add(usb, None, relative,
            content='#!/bin/sh\nexec /usr/local/libexec/marble-busybox.d/busybox "$@"\n').chmod(0o755)
        continue
    if relative == "marble-direct-qt/plugins/egldeviceintegrations/libqeglfs-kms-integration.so":
        path = bundle("native-qt-kms-v7") / relative
    if relative in {"etc/dconf/db/vendor.d/90-marble-screen", "etc/mce/90-marble.ini"}:
        path = src(f"device/marble-std-v1/{relative}")
    destination = add(package, path, relative)
    if relative == "etc/sysconfig/ngfd":
        edit(destination, "NGF_PLUGIN_PATH=/usr/lib64/ngf", "NGF_PLUGIN_PATH=/usr/lib64/marble-ngf")
    if relative.endswith("marble-wayland-client.inc"):
        edit(destination, "# The main-thread Qt Quick loop pairs rendering and Wayland dispatch.\n", "")
        edit(destination, "QSG_RENDER_LOOP=basic", "QSG_RENDER_LOOP=threaded")
        with destination.open("a") as stream:
            stream.write("env QT_QPA_GENERIC_PLUGINS=marblecoveralpha\n"
                         "env SOUP_FORCE_HTTP1=1\n")
    if relative == "etc/sysconfig/nemo-mobile-hw":
        with destination.open("a") as stream:
            stream.write("QSG_RENDER_LOOP=threaded\n"
                         "QT_QPA_GENERIC_PLUGINS=marblecoveralpha\n")
    if relative == "etc/systemd/user/lipstick.service.d/90-marble.conf":
        # Keep the v7 drop-in byte-identical. The KMS-only override is staged separately.
        edit(destination, "MESA_VK_WSI_DEBUG= ", "")
    if relative == "etc/connman/main.conf.d/90-marble.conf":
        # Use low-latency domestic HTTP 204 endpoints so ConnMan online checks do not
        # time out on overseas jolla.com probes and spuriously trigger captive-portal login,
        # configure fast online-check retry intervals, and allow cellular auto-connect.
        edit(
            destination,
            "OnlineCheckMode = one-shot\n",
            "OnlineCheckInitialInterval = 1\n"
            "OnlineCheckMaxInterval = 12\n"
            "Ipv4StatusUrl = http://connect.rom.miui.com/generate_204\n"
            "Ipv6StatusUrl = http://connectivitycheck.platform.hicloud.com/generate_204\n",
        )
        edit(
            destination,
            "DefaultAutoConnectTechnologies = wifi,ethernet\n",
            "DefaultAutoConnectTechnologies = wifi,ethernet,cellular\n"
            "SingleConnectedTechnology = false\n"
            "PreferredTechnologies = wifi,ethernet,cellular,bluetooth\n",
        )

add(config, src("device/marble-std-v1/usr/local/libexec/marble-dt2w-bridge"),
    "usr/local/libexec/marble-dt2w-bridge").chmod(0o755)

p1 = bundle("peripherals-p1p2-v1")
for path in sorted(p1.rglob("*")):
    if path.is_dir() and not path.is_symlink():
        continue
    relative = path.relative_to(p1).as_posix()
    if "/probe-" in relative:
        continue
    if relative.startswith(("lib/modules/", "etc/modules-load.d/", "etc/modprobe.d/")):
        package = kmods
    elif any(key in relative for key in ("nfcd", "libncicore", "marble-nfc")):
        package = adapt("nfc")
    elif "bluetooth.service.d" in relative:
        package = adapt("bluetooth")
    elif any(key in relative for key in ("sensor", "ssc", "slpi", "qrtr-lookup", "QtProject")):
        package = adapt("sensors")
    elif any(key in relative for key in ("peripherals.rules", "marble-hw-prep.service.d")):
        package = config
    else:
        package = adapt("audio")
    add(package, path, relative)
audio = adapt("audio")
tree(audio, bundle("voicecall-audio-v1"), "")
add(audio, "../../lib/firmware/acdbdata/ukee_mtp", "etc/acdbdata/ukee_mtp")
add(audio, "../../algs/mainvolume/ihf", "var/lib/nemo-pulseaudio-parameters/modes/ihf/mainvolume")
add(audio, p1 / "usr/share/marble-peripherals/96-ukee.conf", f"{units}/marble-hw-prep.service.d/96-ukee.conf")
listed_payload(audio, "audio-wired-v1", "FILES", replace=True)

tree(usb, src("device/peripherals/usb-moded/payload"), "")
tree(usb, src("device/peripherals/policy/payload"), "")
# The v5 initramfs probes the hyphenated spelling; Sailfish ships usb_moded.
add(usb, "usb_moded", "usr/sbin/usb-moded")
add(usb, None, "etc/marble-usb-moded/enabled", content="")
add(usb, None, "etc/marble-usb-moded/confirmed", content="")
controller = out / "payload" / usb / "usr/local/libexec/marble-usb-controller"
# Provision the host key on first use even before a user enrolls a login key.
# Both Dropbear services still require public-key authentication.
edit(controller, '    [ -s /root/.ssh/authorized_keys ] || die "root USB SSH key is missing"\n', "")

haptics = adapt("haptics")
haptics_fix = bundle("haptics-fix-v1")
haptics_module = f"lib/modules/{kernel}/extra/marble/qcom-hv-haptics.ko"
add(kmods, haptics_fix / haptics_module, haptics_module, replace=True)
tree(haptics, haptics_fix, "", lambda path: path != haptics_module, replace=True)

suspend = bundle("suspend-fix-v1")
tree(config, suspend / "lib", "lib", replace=True)
tree(adapt("power"), suspend / "usr", "usr")
add(adapt("haptics"), "/etc/marble-ffmemless.ini", "usr/share/ngfd/plugins.d/90-marble-ffmemless.ini")
for plugin in ("callstate", "canberra", "dbus", "devicelock", "gst", "mce", "null", "profile",
               "resource", "route", "streamrestore", "tonegen", "transform"):
    name = f"libngfd_{plugin}.so"
    add(adapt("haptics"), f"../ngf/{name}", f"usr/lib64/marble-ngf/{name}")
add(adapt("haptics"), bundle(std, "") / "ngfd.LICENSE", "usr/share/licenses/adaptation-marble-haptics/ngfd.LICENSE")

hal = adapt("hal-runtime")
hal_bundle = bundle("hal-bt-sensors-v1")
for unit in sorted((hal_bundle / "etc/systemd/system").rglob("*")):
    if unit.is_dir():
        continue
    name = unit.relative_to(hal_bundle / "etc/systemd/system").as_posix()
    if "bluetooth" in name or "bluebinder" in name or "bt-hal." in name:
        package = adapt("bluetooth")
    elif any(key in name for key in ("sensorfwd", "sscrpc", "-ssc-", "-slpi.")):
        package = adapt("sensors")
    else:
        package = hal
    destination = add(package, unit, f"{units}/{name}")
    if package in {adapt("sensors"), adapt("bluetooth")} and destination.name.endswith(".service"):
        edit(destination, "[Unit]\n", "[Unit]\nConditionPathExists=/run/marble-hardware\n")
    if name == "marble-hal-mounts.service":
        edit(destination, "Mount the read-only Marble slot-B Android HAL filesystems", "Mount the verified Marble Android HAL filesystems")
        edit(destination, "After=local-fs.target systemd-udev-trigger.service\n",
             "Wants=marble-fingerprint-ssd.service\n"
             "After=local-fs.target systemd-udev-trigger.service marble-fingerprint-ssd.service\n")
        with destination.open("a") as stream:
            stream.write("\n[Install]\nWantedBy=multi-user.target\n")
for path in sorted((hal_bundle / "usr/libexec/marble-hal").iterdir()):
    if path.name != "marble-hal-mounts":
        add(adapt("bluetooth") if path.name == "bluebinder" else hal, path,
            f"usr/libexec/marble-hal/{path.name}")
add(hal, src("device/hal-bridge/marble-hal-mounts"), "usr/libexec/marble-hal/marble-hal-mounts")
(out / "payload" / hal / "usr/share/marble-hal").mkdir(parents=True)

modem = adapt("modem")
gnss = adapt("gnss")
for version in range(1, 6):
    base = bundle(f"modem-gnss-v{version}")
    for path in sorted(base.rglob("*")):
        if path.is_dir() and not path.is_symlink():
            continue
        relative = path.relative_to(base).as_posix()
        if any(key in relative for key in ("probe-geoclue", "/qmicli", "diagnose-dms-online",
                                             "dms-offline-reason", "marble-geoclue-trial@")):
            continue
        if relative.startswith(("lib/modules/", "etc/modprobe.d/")):
            package = kmods
        else:
            package = modem
        add(package, path, relative, replace=True)

polish = bundle("marble-polish-v1")
for path in sorted(polish.rglob("*")):
    if path.is_dir():
        continue
    relative = path.relative_to(polish).as_posix()
    if relative.endswith("/efs-shadow"):
        continue
    if "/modules-load.d/" in relative:
        package = kmods
    elif "-ir." in relative or path.name in ("ir-spi.ko", "spi-ir.ko"):
        package = adapt("ir") if not relative.endswith(".ko") else kmods
    elif "cpu-governor" in relative:
        package = adapt("power")
    elif relative.endswith(".ko"):
        package = kmods
    else:
        package = modem
    destination = add(package, path, relative, replace=True)
    if relative == "etc/ofono/main.conf":
        # Allow oFono to auto-select a newly inserted data SIM across SIM swaps.
        edit(destination, "AutoSelectDataSim=once", "AutoSelectDataSim=always")

add(modem, src("device/peripherals/modem/ofono-cn-provisioning"), "var/lib/ofono/provisioning")
add(modem, src("device/peripherals/modem/binder.conf"), "etc/ofono/binder.d/90-marble-binder.conf")
for script in ("modem-control", "run-hal"):
    add(modem, src(f"device/peripherals/modem/{script}"), f"usr/libexec/marble-modem/{script}", replace=True)
add(modem, src("device/peripherals/modem/efs-shadow"), "usr/libexec/marble-modem/efs-shadow", replace=True)
# Stage 1B ships the atomic RENAME_EXCHANGE helper beside efs-shadow.
add(modem, bundle("cross-device-core-v1", "") / "marble-efs-exchange", "usr/libexec/marble-modem/marble-efs-exchange")
volte = bundle("volte-data-v1")
for path in sorted(volte.rglob("*")):
    if path.is_dir():
        continue
    relative = path.relative_to(volte).as_posix()
    target = (relative.replace("marble-volte-trial.service", "marble-ims.service")
              .replace("/marble-volte-v1/", "/marble-ims/")
              .replace("/run-ims-trial", "/run-ims").replace("/start-trial", "/start-ims"))
    if relative.endswith("/radio-properties-ims"):
        path = bundle("volte-data-v1", "netd-trial") / "radio-properties-ims"
    if relative.endswith("/hidl-services"):
        path = bundle("volte-data-v1", "netd-trial") / "hidl-services-ims"
    if relative.endswith("/binder-ext-qti.so"):
        path = bundle("volte-sms-v2", "") / "binder-ext-qti.so"
    destination = add(modem, path, target)
    if destination.name in {"marble-ims.service", "start-ims", "run-ims"} or destination.suffix == ".conf":
        data = destination.read_bytes()
        for first, second in ((b"/marble-volte-v1/", b"/marble-ims/"),
                              (b"/run-ims-trial", b"/run-ims"), (b"/start-trial", b"/start-ims"),
                              (b"daemon trial", b"daemon")):
            data = data.replace(first, second)
        destination.write_bytes(data)

add(modem, bundle(hard) / "marble-netd-hal", "usr/libexec/marble-modem/marble-netd-hal")
add(modem, src("systemd/marble-modem/marble-netd-hal.service"), f"{units}/marble-netd-hal.service")
netd = out / "payload" / modem / units / "marble-netd-hal.service"
if "/usr/libexec/marble-volte-v1/" in netd.read_text():
    edit(netd, "/usr/libexec/marble-volte-v1/", "/usr/libexec/marble-modem/")
# Keep the modem chain conditional on physical hardware and make enrollment an
# explicit prerequisite. The standalone HAL mount remains hardware independent.
for unit in sorted((out / "payload" / modem / units).glob("marble-*.service")):
    edit(unit, "[Unit]\n", "[Unit]\nConditionPathExists=/run/marble-hardware\n")
efs = out / "payload" / modem / units / "marble-efs-shadow.service"
edit(efs, "AssertPathExists=", "ConditionPathExists=")
prepare = out / "payload" / modem / units / "marble-modem-prepare.service"
edit(prepare, "[Unit]\n", "[Unit]\nConditionPathExists=/var/lib/marble-efs-approved-backup/COMPLETE\n")
for name in ("marble-radio-hal.service", "marble-ims.service"):
    unit = out / "payload" / modem / units / name
    if "[Install]" not in unit.read_text() and name == "marble-ims.service":
        with unit.open("a") as stream:
            stream.write("\n[Install]\nWantedBy=marble-radio-hal.service\n")
geoclue_units = "marble-geoclue@.service marble-geoclue-bridge.socket marble-geoclue-bridge@.service"
files(gnss, src("systemd/marble-modem"), geoclue_units, units)
# Keep the build input pinned without installing the C source in the RPM.
bridge_source = src("device/packaging/marble-geoclue-bridge.c")
sources[str(bridge_source.relative_to(project))] = digest(bridge_source)
shutil.copy2(bridge_source, out / bridge_source.name)

camera = adapt("camera")
capture = bundle("camera-capture-v3", "")
camera_root = "usr/libexec/marble-camera-capture-v3/camera"
tree(camera, capture / "camera", camera_root, lambda path: not path.endswith("SHA256SUMS"))
for name in ("probe-camera-frames.sh", "check-capture.sh"):
    add(camera, src(f"device/peripherals/camera/viewfinder/{name}"),
        f"{camera_root}/{name}", replace=True).chmod(0o755)
integration = capture / "integration"
add(camera, integration / "libgstmarblecamera.so", "usr/lib64/gstreamer-1.0/libgstmarblecamera.so")
add(camera, integration / "libgstmarblevideobackend.so",
    "usr/lib64/qt5/plugins/video/declarativevideobackend/libgstmarblevideobackend.so")
add(camera, integration / "80-marble-camera.conf", "var/lib/environment/nemo/80-marble-camera.conf")
add(camera, bundle("camera-viewfinder-v2", "integration") / "90-marble-ohm-policy.conf",
    "etc/dbus-1/system.d/90-marble-ohm-policy.conf")
add(camera, f"../../libexec/marble-camera-capture-v3/camera/openh264",
    "usr/lib64/gstreamer-1.0/marble-openh264")
add(camera, integration / "marble-camera-hal.socket", f"{units}/marble-camera-hal.socket")
camera_service = add(camera, integration / "marble-camera-hal.service", f"{units}/marble-camera-hal.service")
edit(camera_service, "[Unit]\n", "[Unit]\nConditionPathExists=/run/marble-hardware\n")
modules = bundle("camera-suspend-v1", "camera") / "modules.load"
sources[str(modules.relative_to(project))] = digest(modules)
module_args = " ".join(line.removesuffix(".ko") for line in modules.read_text().splitlines())
edit(camera_service, "[Service]\n", "[Service]\nEnvironment=ANDROID_I18N_ROOT=/system\n"
     f"ExecStartPre=/sbin/modprobe -a {module_args}\n")
camera_dir = out / "payload" / camera / camera_root
for folder in (camera_dir, camera_dir / "runtime"):
    add(camera, None, f"{folder.relative_to(out / 'payload' / camera)}/SHA256SUMS", content="")
    checksum_tree(folder)
for path in sorted(bundle("camera-suspend-v1", "camera").rglob("*.ko")):
    matches = [name for name in owners if name.startswith("lib/modules/") and Path(name).name == path.name]
    if len(matches) > 1:
        raise ValueError(f"Ambiguous kernel module: {path}")
    target = matches[0] if matches else f"lib/modules/{kernel}/extra/marble-camera/{path.name}"
    if not matches or digest(path) != digest(out / "payload" / kmods / target):
        add(kmods, path, target, replace=bool(matches))
wlan_link = add(config, bundle("camera-suspend-v1", "wlan-pin") / "90-marble-wlan-name.link",
                "usr/lib/systemd/network/90-marble-wlan-name.link")
edit(wlan_link, "Path=pci-0000:01:00.0\n", "Path=*pci-0000:01:00.0\n")

fp = adapt("fingerprint")
fp_dir = "usr/libexec/marble-fingerprint"
tree(fp, bundle("fingerprint-v2") / fp_dir, fp_dir, lambda p: not p.startswith("probe-"))
tree(fp, bundle("fingerprint-v3") / fp_dir, fp_dir, lambda p: not p.startswith("probe-"), replace=True)
tree(fp, bundle("fingerprint-v3-fix2"), fp_dir, lambda p: not p.endswith(".service"), replace=True)
tree(fp, bundle("fingerprint-v3-enroll-fix"), fp_dir, lambda p: p != "run-hal", replace=True)
add(fp, src("device/peripherals/fingerprint/v3/run-hal"), f"{fp_dir}/run-hal", replace=True)
add(fp, src("device/peripherals/fingerprint/v2/ssd-view"), f"{fp_dir}/ssd-view", replace=True)
add(fp, src("device/peripherals/fingerprint/v3/stop-trial"), f"{fp_dir}/stop-trial", replace=True)
fp_unit = add(fp, bundle("fingerprint-v3-fix2") / "marble-fp-hal.service", f"{units}/marble-fp-hal.service")
edit(fp_unit, "[Unit]\n", "[Unit]\nConditionPathExists=/run/marble-hardware\n")
edit(fp_unit, "Requires=marble-hal-mounts.service\nAfter=marble-hal-mounts.service\n",
     "Requires=marble-fingerprint-ssd.service marble-hal-mounts.service\n"
     "After=marble-fingerprint-ssd.service marble-hal-mounts.service\n")
edit(fp_unit, "RuntimeDirectoryMode=0700\n", "RuntimeDirectoryMode=0700\nRuntimeDirectoryPreserve=yes\n")
edit(fp_unit, "# Drain the entire service cgroup before stop-trial closes the SSD snapshot.\n",
     "# Drain the entire service cgroup before cleaning up the HAL runtime.\n")
with fp_unit.open("a") as stream:
    stream.write("\n[Install]\nWantedBy=multi-user.target\n")
add(fp, bundle("fingerprint-v2") / "etc/udev/rules.d/80-marble-goodix-fingerprint.rules",
    "lib/udev/rules.d/80-marble-goodix-fingerprint.rules")
goodix_module = f"lib/modules/{kernel}/extra/marble/goodix_tee.ko"
add(kmods, bundle("fingerprint-v2") / goodix_module, goodix_module)
files(fp, src("systemd/marble-fingerprint"),
      "marble-fingerprint-ssd.service marble-fingerprint-ready.path sailfish-fpd.service.d/80-marble-fingerprint.conf", units)

bootctrl = adapt("bootctrl")
add(bootctrl, bundle("standalone-v1", "") / "marble-bootctrl", "usr/local/libexec/marble-bootctrl")
add(bootctrl, src("systemd/marble-std-v1/system/marble-boot-successful.service"), f"{units}/marble-boot-successful.service")
tree(config, bundle("standalone-v1", "hardening/etc/systemd"), "usr/lib/systemd")
add(config, bundle("proper-v1", "") / "marble-hw-release", "etc/hw-release")
add(config, bundle("proper-v1", "") / "marble-ssu-board.ini", "usr/share/ssu/board-mappings.d/90-marble.ini")
dsme = add(config, bundle("proper-v1", "") / "marble-dsme-modules.conf", "etc/dsme/modules.conf")
edit(dsme, "state.so\n", "runlevel.so\nstate.so\n")
dsme.write_text("heartbeat.so\n" + dsme.read_text() + "iphb.so\n")
graphics = adapt("graphics")
add(graphics, "/marble-gpu/share/vulkan/icd.d/marble-freedreno.json",
    "usr/share/vulkan/icd.d/marble-freedreno.json")
add(graphics, bundle("cover-alpha-fix-v1") / "libmarblecoveralpha.so", "usr/lib64/qt5/plugins/generic/libmarblecoveralpha.so")
add(graphics, bundle("qtwayland-shm-premul", "") / "libQt5Compositor.so.5.6.3", "marble-direct-qt/lib/libQt5Compositor.so.5.6.3")
add(graphics, "libQt5Compositor.so.5.6.3", "marble-direct-qt/lib/libQt5Compositor.so.5.6")
add(graphics, "libQt5Compositor.so.5.6.3", "marble-direct-qt/lib/libQt5Compositor.so.5")
add(graphics, "libQt5Compositor.so.5.6.3", "marble-direct-qt/lib/libQt5Compositor.so")
for name in ("jolla-calculator", "jolla-clock", "jolla-notes",
             "jolla-weather", "sailfish-weather", "jolla-filemanager", "sailfish-filemanager"):
    add(graphics, None, f"etc/sailjail/permissions/{name}.profile",
        content="include /etc/sailjail/permissions/marble-wayland-client.inc\n")

for package in (config, graphics, gnss, adapt("nfc"), hal):
    for path in sorted(src(f"device/packaging/assets/{package}").rglob("*")):
        if path.is_file():
            relative = path.relative_to(src(f"device/packaging/assets/{package}"))
            add(package, path, relative.as_posix())

add(config, "/var/lib/environment/nemo/90-marble-soup.conf", "usr/lib/environment.d/90-marble-soup.conf")
add(config, "zh_cn_pinyin.qml",
    "usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.qml")
add(config, "MarblePinyinInputHandler.qml",
    "usr/share/maliit/plugins/com/jolla/handlers/Xt9CpInputHandler.qml")
# jolla-sessions-qt5 pulls OpenSSH into charging-only boot regardless of presets.
# Keep the dependency masks ahead of the vendor directory and outside the
# /etc tree traversed by systemctl disable when Remote Connection is turned off.
for name in ("sshd-keys.service", "sshd.socket"):
    add(config, "/dev/null", f"usr/local/lib/systemd/system/actdead-pre.target.wants/{name}")

# Media and torch packages are retained byte-for-byte from their verified builds.
external = out / "external"
external.mkdir()
for name, folder in ((hard, "rpms"), ("peripherals-p1p2-v1", "rpms")):
    for rpm in sorted(bundle(name, folder).glob("*.rpm")):
        shutil.copy2(rpm, external / rpm.name)
        sources[str(rpm.relative_to(project))] = digest(rpm)

(out / "source-lock.tsv").write_text("".join(f"{value}\t{path}\n" for path, value in sorted(sources.items())))
(out / "inventory.tsv").write_text("path\tpackage\tsource\n" + "".join(
    "\t".join(own) + "\n" for own in sorted(changes)
))
