#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
cd /marble-native-nfc
test "$(cat kernel.release)" = "$(uname -r)"
"$bb" sha256sum -c modules.SHA256SUMS >/dev/null
while IFS= read -r module; do
    name=$(printf '%s' "${module%.ko}" | tr '-' '_')
    if [ ! -d "/sys/module/$name" ]; then
        "$bb" insmod "modules/$module"
    fi
done < modules.load

for _ in 1 2 3 4 5 6; do
    [ ! -r /sys/class/qti-nfc/nq-nci/dev ] || break
    sleep 1
done
IFS=: read -r major minor < /sys/class/qti-nfc/nq-nci/dev
[ -c /dev/nq-nci ] || "$bb" mknod -m 0660 /dev/nq-nci c "$major" "$minor"
test "$(stat -Lc '%t:%T' /dev/nq-nci)" = "$(printf '%x:%x' "$major" "$minor")"
chown nfc:nfc /dev/nq-nci
chmod 0660 /dev/nq-nci
install -d -m 0750 -o nfc -g nfc /var/lib/nfcd

systemctl start marble-native-nfc.service
for _ in 1 2 3 4 5 6; do
    if busctl --system call org.sailfishos.nfc.daemon / org.sailfishos.nfc.Daemon GetAdapters 2>/dev/null |
        grep -Fq '"/nfc0"'; then
        printf '%s\n' 'marble_native_nfc=service-ready|adapter=/nfc0|driver=qcom,sn-nci'
        exit 0
    fi
    systemctl is-active --quiet marble-native-nfc.service
    sleep 1
done
exit 1
