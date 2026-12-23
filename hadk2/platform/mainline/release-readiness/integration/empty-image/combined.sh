#!/bin/sh
# Source from isolate.sh only. The lower tree is a newly installed private RAM root.
set -eu
[ "$$" = 1 ] && [ "$mode" = combined ] && [ "$PWD" = "$base" ]
[ -e "$r/usr/share/marble-init-policy/SHA256SUMS" ] && [ ! -e "$r/etc/marble-trial9" ]
safe_dir "$r/home"
[ "$(findmnt -nr -o TARGET --target "$r/home")" = "$w" ] ||exit 63
(
 cd "$r"
 find home -maxdepth 4 -exec stat -c 'package_home=%n|kind=%F|mode=%u:%g:%a' '{}' ';' | head -28
 [ "$(ls -1A home)" = appsupport-root ] && [ ! -L home/appsupport-root ] ||exit 63
 [ "$(stat -c %u:%g:%a home/appsupport-root)" = 500000:500000:700 ]
 [ -z "$(ls -A home/appsupport-root)" ]
 [ -z "$(find home -type f -print -quit)" ] ||exit 63
)
echo "journal=$(stat -c %u:%g:%a "$r/var/log/journal")|machine_id_bytes=$(stat -c %s "$r/etc/machine-id")"
for path in usr/bin/timed usr/sbin/mms-engine;do
 caps=$(getcap "$r/$path")
 echo "filecap=$path|value=${caps#"$r/$path"}"
done
for path in "$r/etc/oneshot.d/0/"* "$r/etc/oneshot.d/0/late/"*;do
 [ -f "$path" ] && echo "first_start_task=${path##*/}"
done
for part in sys proc run dev;do umount -R "$r/$part"; done
safe_dir "$r"
cd "$r"
"$bb" sha256sum -s -c "$base/before.sha256" || { sha256sum -c "$base/before.sha256" |grep -v ': OK$';exit 64; }
"$bb" sha256sum -s -c "$base/defaults.sha256" || { sha256sum -c "$base/defaults.sha256";exit 64; }
cd "$base"
testdir=$w/holder
vroot=$testdir/sysroot
mkdir -p "$w/upper" "$w/work" "$testdir/bin" "$testdir/proc/device-tree/chosen" "$vroot"
cp "$bb" "$testdir/bin/busybox";chmod 700 "$testdir/bin/busybox"
cp guard validate.sh "$testdir/"
cp cmdline "$testdir/proc/cmdline"
cp bootargs "$testdir/proc/device-tree/chosen/bootargs"
mount -t overlay -o "lowerdir=$r,upperdir=$w/upper,workdir=$w/work,nosuid,nodev" overlay "$vroot"
[ "$(findmnt -nro FSTYPE --mountpoint "$vroot")" = overlay ]
chmod 755 "$vroot"
for dir in proc dev run sys home;do safe_dir "$vroot/$dir";chmod 755 "$vroot/$dir";done
[ ! -e "$vroot/run/profile" ]
mkdir "$vroot/run/profile"
cp -R settings regular links before.sha256 after.sha256 defaults.sha256 "$vroot/run/profile/"
limited "$vroot" /bin/sh -s < "$base/prepare-files.sh"
rm -r -- "$vroot/run/profile"
limited "$testdir" /bin/busybox sh /validate.sh
cooldown profile
. "$base/android.sh"
. "$base/layers.sh"
cd "$base"
umount "$vroot"
[ ! -e "$r/etc/marble-trial9" ] && [ ! -e "$r/etc/systemd/system/marble-ab-mark-successful.service.d/99-offline-trial.conf" ]
(cd "$r"; "$bb" sha256sum -s -c "$base/before.sha256")
echo 'private_profile=removed|lower_digests=unchanged'
. "$base/roundtrip.sh"
