#!/bin/sh
# Exercise only environment lookup in a transient test profile. No Sailjail
# permissions are requested or changed. Do not launch any UI or media process.
set -eu
umask 077
echo boot=$(cat /proc/sys/kernel/random/boot_id)
rpm -V --noscripts firejail sailjail
bb=/usr/libexec/marble-official/busybox
command -v firejail
for tool in printenv env;do command -v "$tool";done
w=$(mktemp -d /run/marble-gst-profile.XXXXXXXX)
trap 'rm -rf -- "$w"' EXIT
cat > "$w/codec.profile" <<'PROFILE'
env GST_PLUGIN_PATH_1_0=/usr/lib64/marble-iris/gstreamer-1.0
env GST_REGISTRY_1_0=${HOME}/.cache/com.jolla/gallery/registry-marble-iris.bin
PROFILE
chmod 711 "$w";chmod 644 "$w/codec.profile"
"$bb" timeout -k 1 9 runuser -u defaultuser -- firejail --quiet --profile="$w/codec.profile" /usr/bin/printenv GST_PLUGIN_PATH_1_0 GST_REGISTRY_1_0 </dev/null
