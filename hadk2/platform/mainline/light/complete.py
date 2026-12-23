"""Exercise the complete installed MCE module set on a private bus only."""
from live import *
def render_full(d,patched=False):
    parts,prog,outer,view=source(d)
    prog=prog.split('view_pid=')[0]+'''finish() {
 rc=$?
 trap - EXIT HUP INT TERM
 [ ! -e "$w/view/usr" ] ||exit 84
 rm -rf -- "$w" ||rc=85
 after=$(identities) ||rc=86
 echo "$after"
 [ "$before" = "$after" ] ||rc=87
 [ ! -e "$w" ] ||rc=88
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 92' HUP TERM INT
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
"$bb" timeout -k 2 21 taskset -c 0 nice -n 19 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh view.sh
'''
    view=view[:view.index('plugin=/usr/lib64/sensord-qt5')]+'''mount --bind /proc/pressure/memory "$r/proc/pressure/memory"
cp /etc/sailfish-release "$r/etc/"
printf 'root:x:0:0::/:/bin/sh\\n' > "$r/etc/passwd"
printf 'root:x:0:\\nsystem:x:1000:\\n' >"$r/etc/group"
printf 'passwd: files\\ngroup: files\\n' >"$r/etc/nsswitch.conf"
echo 818dcdba407549bc9ded6e6288eabd94 > "$r/etc/machine-id"
mkdir -p "$r/etc/mce" "$r/var/lib/mce" "$r/run/mce" "$r/run/dsme"
ln -s /run "$r/var/run"
cp /etc/mce/*.ini /etc/mce/91-marble-dt2w.conf "$r/etc/mce/"
mv "$r/etc/mce/93-marble-memory.ini" "$r/run/provider.ini"
echo "87f225f6ca05179e05f0829525a76c7e07b50a734b7ed7c53b46cf91b863e00b  $r/run/provider.ini"|sha256sum -c -
lcd=$r/sys/class/backlight/ae94000.dsi.0
mkdir -p "$lcd/device/of_node"
[ "$(stat -f -c %T "$lcd")" = tmpfs ]
echo 4095 > "$lcd/max_brightness"
echo 0 > "$lcd/brightness"
echo 4 > "$lcd/bl_power"
printf 'xiaomi,marble-m16t-36-0d-0b\\000' >"$lcd/device/of_node/compatible"
printf '/system/osso/dsm/display/max_display_brightness_levels=100\\n/system/osso/dsm/display/display_brightness_level_step=1\\n/system/osso/dsm/display/display_brightness=95\\n/system/osso/dsm/display/als_enabled=true\\n/system/osso/dsm/display/als_autobrightness=true\\n' > "$r/etc/mce/99-private.conf"
cp inner.sh "$r/run/"
exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/tmp LC_ALL=C chroot "$r" /bin/sh /run/inner.sh
'''
    files={'inner.sh':(here/'complete-inner.sh').read_bytes()}
    if patched:
        obj=d/'display1/display.so'
        need(sha(obj.read_bytes())=='cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8','display candidate')
        files['display.so']=obj.read_bytes()
        view=rep(view,'cp inner.sh','''chmod 755 display.so
target=$r/usr/lib64/mce/modules/display.so
mount --bind "$PWD/display.so" "$target"
mount -o remount,bind,ro,nosuid,nodev "$target"
sha256sum "$target"
cp inner.sh''')
    files['view.sh']=view.encode()
    return pack(files,prog)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    write(d,sys.argv[2],render_full(d,sys.argv[3]=='patch'))
