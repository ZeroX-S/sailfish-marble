#!/busybox sh
# systemd runs this from tmpfs with the previous root at /oldroot.
set -eu

bb=/busybox
case "${1:-}" in
    halt|poweroff) verb=$1 ;;
    *) verb=reboot ;;
esac

finish()
{
    printf '<5>marble_halium_sidecar_shutdown=%s\n' "$1" > /dev/kmsg || :
    "$bb" sync
    exec "$bb" "$verb" -f
}

read -r loop < /sidecar-loop || finish 'blocked|reason=loop-metadata'
read -r userdata < /sidecar-userdata || finish 'blocked|reason=userdata-metadata'
case "$loop" in loop[0-9]*) ;; *) finish 'blocked|reason=loop-device' ;; esac
case "$userdata" in ''|*[!a-zA-Z0-9_-]*) finish 'blocked|reason=userdata-device' ;; esac

backing_file=/sys/class/block/$loop/loop/backing_file
outer_mount=/sys/fs/ext4/$userdata
storage=userdata
if [ -e /sidecar-storage ]; then
    read -r storage < /sidecar-storage && [ "$storage" = ram-copy ] || finish 'blocked|reason=storage-metadata'
fi
[ -e "$backing_file" ] || finish 'blocked|reason=missing-root-loop'
if [ "$storage" = ram-copy ]; then
    [ ! -d "$outer_mount" ] && [ "$("$bb" cat "/sys/class/block/$userdata/ro")" = 1 ] ||
        finish 'blocked|reason=userdata-not-isolated'
else
    [ -d "$outer_mount" ] || finish 'blocked|reason=missing-outer-mount'
fi
# Detach the whole old tree, including its copies of the API mounts.
"$bb" umount -ld /oldroot || finish 'blocked|reason=root-unmount'
# Loop autoclear releases the reference that pins the detached outer mount.
for attempt in 1 2 3 4 5; do
    if [ ! -e "$backing_file" ] && [ ! -d "$outer_mount" ]; then
        if [ "$storage" = ram-copy ]; then
            finish "ready|loop=$loop|userdata=$userdata|unmounted=ram-copy"
        fi
        finish "ready|loop=$loop|userdata=$userdata|unmounted=both"
    fi
    "$bb" sleep 1
done
finish 'blocked|reason=backing-unmount-timeout'
