trap 'rc=$?; if [ "$rc" != 0 ];then tail -45 mce.log|cut -c1-162;fi;exit "$rc"' EXIT
capsh --drop=all --no-new-privs --shell=/bin/sh -- -c 'exec ./virtual-ui' > ack.log 2>&1 &
ui=$!
sleep .15
grep -Fxq 'fake_ui=ready' ack.log || { cat ack.log;exit 53; }
capsh --groups=1000 --drop=all --no-new-privs --shell=/bin/sh -- -c 'exec /usr/libexec/marble-als/mce --systemd --force-stderr -v -v -v' >mce.log 2>&1 &
pid=$!
sleep .6
kill -0 "$pid"
id=$(stat -Lc %i /usr/lib64/mce/modules/display.so)
awk -v ino="$id" '$2~/x/&&$6~/^\/usr\/lib64\/mce\/modules\/.*[.]so$/{n++;if($6~/\/display[.]so$/&&$5==ino)match_inode++;if($6~/\/virtual-state[.]so$/)driver++}END{print "module_count="n"|display_match="match_inode"|state_driver="driver;exit n!=25||match_inode!=1||driver!=1}' "/proc/$pid/maps"
for n in "$ui" "$pid";do
 grep -Eq '^CapEff:[[:space:]]+0+$' "/proc/$n/status"
 grep -Eq '^CapBnd:[[:space:]]+0+$' "/proc/$n/status"
done
echo "memory=$(api get_memory_level)|settings=$(api get_config o /system/osso/dsm/display/display_brightness)"
for n in $(seq 1 34);do
 live=$(api get_display_status)
 echo "sample=$n|state=$live|power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|level=$(cat /sys/class/backlight/ae94000.dsi.0/brightness)"
 sleep .18
done
kill -0 "$pid";kill -0 "$ui"
kill -TERM "$pid"
rc=0;wait "$pid"||rc=$?
kill -TERM "$ui";wait "$ui" ||:
cat ack.log
grep -E 'virtual_tick|_stm_trans\(\):|brightness from|active brightness:|initial display mode|init.*fail|level=1([^0-9]|$)|call setUpdatesEnabled' mce.log |head -130 |cut -c1-173
echo "exit_mce=$rc"
[ "$rc" = 0 ] && grep -q '^virtual_tick=29' mce.log ||exit 51
[ "$(grep -c '^ack=1' ack.log)" -ge 2 ] ||exit 52
echo 'private_cycle=finished|no_device=1'
