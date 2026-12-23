# Scoped to the newly assembled, inactive, pre-boot tree after the trial
# profile passed on this exact root. No host filesystem is exported.
(
    set -eu
    [ "$$" = 1 ] && [ "$mode" = combined ] && [ "$PWD" = "$base" ]
    [ "$vroot" = "$w/holder/sysroot" ] && [ "$r" = "$w/tool/target" ]
    [ "$(realpath "$vroot")" = "$vroot" ] && [ "$(findmnt -nro FSTYPE --mountpoint "$vroot")" = overlay ]
    [ "$(findmnt -nro FSTYPE --mountpoint "$w")" = tmpfs ]
    [ "$(readlink /proc/1/ns/mnt)" = "$(readlink /proc/self/ns/mnt)" ]
    [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
    [ -z "$(awk -v x="$vroot/" 'index($5,x)==1{print $1}' /proc/self/mountinfo)" ]
    for f in proc dev sys run android;do
        safe_dir "$vroot/$f"
        [ -z "$(ls -A "$vroot/$f")" ] ||exit 101
    done
    [ -d "$vroot/home/appsupport-root" ] && [ "$(ls -A "$vroot/home")" = appsupport-root ] &&
       [ -z "$(ls -A "$vroot/home/appsupport-root")" ] && [ ! -e "$vroot/home/defaultuser" ] ||exit 102
    [ -f "$vroot/etc/machine-id" ] && [ ! -L "$vroot/etc/machine-id" ] && [ ! -s "$vroot/etc/machine-id" ]
    [ ! -e "$vroot/root/.ssh" ] && [ ! -e "$vroot/etc/hostname" ]
    [ -z "$(find "$vroot/etc/ssh" -type f -name 'ssh_host_*' -print -quit)" ]
    [ ! -e "$vroot/var/lib/marble-halium/partitions/system" ] && [ ! -e "$vroot/var/lib/marble-halium/partitions/odm" ]
    [ ! -e "$vroot/run/marble-hardware" ] && [ ! -e "$vroot/run/dbus" ]
    # Empty installation only. Account files are from RPM scripts in the
    # isolated target, never from the host. Refuse provisioned accounts.
    for file in shadow gshadow;do
        cfg="$vroot/etc/$file"
        if [ ! -e "$cfg" ];then continue;fi
        [ -f "$cfg" ] && [ ! -L "$cfg" ] && [ "$(readlink -f "$cfg")" = "$cfg" ]
        awk -F: '$2!~/^[!*]*$/{bad=1} END{exit bad+0}' "$cfg" ||exit 103
    done
    mkdir "$tool/selected"
    cp "$base/snapshot" "$tool/snapshot"
    chmod 700 "$tool/snapshot"
    echo "SCANNER_PIN  $tool/snapshot"|"$bb" sha256sum -s -c -
    echo "785ea9b924bff66a07cc89da74c77a4c8c9f3d1fbdbf25bdf560cc433e35a2ac  $tool/usr/lib64/libcrypto.so.3"|"$bb" sha256sum -s -c -
    mount --bind "$vroot" "$tool/selected"
    mount -o remount,bind,ro,nosuid,nodev,noexec "$tool/selected"
    [ "$(stat -Lc %d:%i "$tool/selected")" = "$(stat -Lc %d:%i "$vroot")" ]
    [ "$(findmnt -nro FSTYPE --mountpoint "$tool/selected")" = overlay ]
    [ -z "$(awk -v x="$tool/selected/" 'index($5,x)==1{print $1}' /proc/self/mountinfo)" ]
    (cd "$tool/selected";"$bb" sha256sum -s -c "$base/after.sha256")
    echo "profile_export=private|read_only=1|nested=0|credentials=unconfigured|machine_id=empty|users=0"
    [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 340 ]
    [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
    umask 077
    (
      ulimit -f 295000
      ulimit -v 305000
      ulimit -t 66
      limited "$tool" /snapshot --installed-private-root < "$base/known" >"$w/output"
    )
    [ "$(stat -c %s "$w/output")" -gt 1500000 ] && [ "$(stat -c %s "$w/output")" -lt 125000000 ]
    umount "$tool/selected"
    rmdir "$tool/selected"
    rm -f "$tool/snapshot"
    echo "capture_bytes=$(stat -c %s "$w/output")|hash=$(sha256sum "$w/output"|cut -d' ' -f1)"
    "$bb" timeout -k 2 85 "$bb" gzip -1 -c "$w/output" >"$w/output.gz"
    echo "compressed=$(stat -c %s "$w/output.gz")|hash=$(sha256sum "$w/output.gz"|cut -d' ' -f1)"
    [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
    [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
    echo "capture_begin=${base##*/}"
    # Limit the response to one MiB/s, retaining a single gzip stream.
    n=0
    length=$(stat -c %s "$w/output.gz")
    while [ $((n*786432)) -lt "$length" ];do
        "$bb" dd if="$w/output.gz" bs=786432 skip="$n" count=1 2>/dev/null |"$bb" base64
        n=$((n+1))
        sleep 1
    done
    echo "capture_end=${base##*/}"
    rm -f "$w/output" "$w/output.gz"
    (cd "$vroot";"$bb" sha256sum -s -c "$base/after.sha256")
    echo 'snapshot_cleanup=1|retained_target=unchanged'
)
