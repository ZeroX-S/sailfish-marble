#!/bin/sh
# Run at the repository root on the Mac with the build already completed in Lima.
set -eu
s=device/peripherals/camera
v=$s/viewfinder
p=work/builds/camera-viewfinder-v2
w=/var/lib/marble-hadk/build-camera-viewfinder
mkdir -p "$p/camera" "$p/integration" "$p/client-rpms"
for script in probe-camera-frames.sh probe-native-camera-stage.sh; do cp "$s/$script" "$p/camera/"; done
for script in check-capture.sh probe-camera-frame-safe.sh probe-camera-frame-traced.sh serve.sh vendor.sha256; do
    cp "$v/$script" "$p/camera/"
done
printf 'camera-viewfinder-v2\n' > "$p/camera/viewfinder.release"
cp "$v"/80-marble-camera.conf "$v/marble-camera-hal.socket" "$v/marble-camera-hal.service" "$p/integration/"
cp device/marble-std-v1/etc/dbus-1/system.d/90-marble-ohm-policy.conf "$p/integration/"
cp "$v/install-viewfinder.sh" "$v/rollback-viewfinder.sh" "$p/"
limactl copy "marble-hadk:$w/camera-frame-probe" "$p/camera/"
limactl copy "marble-hadk:$w/check-camera-grant" "$p/camera/"
limactl copy "marble-hadk:$w/dispatch-camera" "$p/camera/"
limactl copy "marble-hadk:$w/libgstmarblecamera.so" "$p/integration/"
limactl shell marble-hadk sh -c 'cd /var/lib/marble-hadk/build-camera-viewfinder/rpms && ls libdres-[0-9]* ohm-plugin-resolver-[0-9]* ohm-plugin-ruleengine-[0-9]* ohm-plugin-signaling-[0-9]* policy-settings-common-[0-9]* prolog-resourcepolicy-extensions-[0-9]* libprolog-[0-9]* swi-prolog-[0-9]* swi-prolog-library-core-[0-9]* swi-prolog-library-[0-9]* swi-prolog-runtime-lib-[0-9]* jolla-camera-[0-9]* mapplauncherd-booster-silica-qt5-media-[0-9]* qt5-qtdeclarative-import-multimedia-[0-9]* qt5-qtmultimedia-plugin-mediaservice-gstcamerabin-[0-9]* qt5-qtmultimedia-plugin-mediaservice-gstmediaplayer-[0-9]*' |
while IFS= read -r rpm; do limactl copy "marble-hadk:$w/rpms/$rpm" "$p/client-rpms/$rpm"; done
test "$(find "$p/client-rpms" -name '*.rpm' | wc -l)" -eq 16
mkdir -p "$p/camera/runtime"
limactl shell marble-hadk -- tar -cf - -C /var/lib/marble-hadk/build-camera-suspend/viewfinder-v2-runtime \
    bin lib receive-android-logdw run-timeout.sh | tar -xf - -C "$p/camera/runtime"
(cd "$p/camera/runtime" && shasum -a 256 bin/* lib/* receive-android-logdw run-timeout.sh > SHA256SUMS)
chmod 0755 "$p/install-viewfinder.sh" "$p/rollback-viewfinder.sh" "$p"/camera/*.sh "$p/camera/camera-frame-probe"
(cd "$p/camera" && shasum -a 256 *.sh camera-frame-probe check-camera-grant dispatch-camera vendor.sha256 viewfinder.release > SHA256SUMS)
(cd "$p"
 find camera client-rpms integration -type f -print | LC_ALL=C sort > .manifest-files
 printf '%s\n' install-viewfinder.sh rollback-viewfinder.sh >> .manifest-files
 if [ -d evidence ]; then find evidence -type f -print | LC_ALL=C sort >> .manifest-files; fi
 xargs shasum -a 256 < .manifest-files > SHA256SUMS
 rm .manifest-files
 shasum -a 256 -c SHA256SUMS >/dev/null)
