last="lxc.mount.entry = /run/marble-halium/hardware-policy/health-capacity.so $provider none bind,ro,nosuid,nodev 0 0"
[ "$(tail -1 "$out/android.conf")" = "$last" ]
echo "$result_hash  $out/health-capacity.so"|sha256sum -c -
cp -p "$out/health-capacity.so" sample-copy
cmp "$src/$provider" "$copy/$provider"
echo "$health_hash  $src/$provider"|sha256sum -c -
[ "$(stat -c %d:%i "$src/$provider")" != "$(stat -c %d:%i "$out/health-capacity.so")" ]
# Rebuild the original as a stream, reject any other changes.
{
 "$bb" head -c 26595 sample-copy
 printf '%s' /sys/class/power_supply/battery/capacity
 "$bb" tail -c +26636 sample-copy
} | cmp - "$src/$provider"
echo 'rodata=26595:26635|outside=identical|old=40|new=40'
printf 'x' >>"$out/health-capacity.so"
reject --view-withdraw changed
cp -p sample-copy "$out/health-capacity.so"
ln "$out/health-capacity.so" extra-link
reject --view-withdraw changed
rm extra-link
cp -p "$out/android.conf" saved-config
printf '\n' >>"$out/android.conf"
reject --view-withdraw changed
cp -p saved-config "$out/android.conf"
echo "withdrawal_controls=3|temporary=restored"
