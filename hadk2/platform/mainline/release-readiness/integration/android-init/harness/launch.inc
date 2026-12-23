# Test the exact packaged helper in a detached view of the identical board inputs.
launcher=$board/usr/libexec/marble-policy-launch
[ ! -L "$launcher" ] && [ -d "$launcher" ]
(cd "$launcher"; sha256sum -c launcher.sha256)
[ "$(stat -c %a "$launcher/select.sh")" = 755 ]
grep -Fqx 'ExecStart=/usr/libexec/marble-policy-launch/select.sh start' "$board/usr/lib/systemd/system/droid-hal-init.service.d/zzz-marble-hardware-policy.conf"
for val in 'console=tty0' 'marble.hardware_policy=0 quiet' 'xmarble.hardware_policy=1';do
 [ "$(printf '%s\n' "$val"|awk -f "$launcher/select.awk")" = original ]
done
[ "$(printf '%s\n' 'quiet marble.hardware_policy=1 loglevel=3' |awk -f "$launcher/select.awk")" = candidate ]
for val in 'marble.hardware_policy' 'marble.hardware_policy=Y' 'marble.hardware_policy=2' 'marble.hardware_policy=1 marble.hardware_policy=0' 'marble.hardware_policy=1 marble.hardware_policy=1' 'quiet -- marble.hardware_policy=1';do
 if printf '%s\n' "$val"|awk -f "$launcher/select.awk" > "not-selected";then exit 81;fi
 [ ! -s not-selected ]
done
echo "selector=pass|defaults=3|explicit=1|rejected=6"
apply_policy(){
 /bin/sh "$launcher/prepare.sh" "$1" "$view"
}
reject(){
 rc=0
 apply_policy "$1" > err 2>&1 ||rc=$?
 [ "$rc" = 49 ] && grep -Fxq "policy_error=$2" err || { tail -8 err;exit 82; }
 echo "prepare_rejected=$2"
 [ -z "$(find "$stage" -name '.hardware.*' -print -quit)" ] ||exit 83
}
reject --view-stage stage-owner
chmod 755 "$stage"
cp "$base" saved-base
printf '\n' >> "$base"
rc=0
apply_policy --view-stage > err 2>&1 ||rc=$?
[ "$rc" = 40 ] && grep -Fxq stage_refused=binder err && [ ! -e "$out" ] ||{ tail -7 err;exit 84; }
echo 'prepare_rejected=binder'
cp saved-base "$base"
[ -z "$(find "$stage" -name '.hardware.*' -print -quit)" ]
touch "$copy/vendor/etc/init/marble-extra.rc"
reject --view-stage count
rm "$copy/vendor/etc/init/marble-extra.rc"
apply_policy --view-stage
[ "$(stat -c %u:%g:%a "$out")" = 0:0:700 ]
reject --view-stage occupied
touch "$out/foreign"
reject --view-withdraw changed
[ -f "$out/foreign" ]
rm "$out/foreign"
cmp "$base" saved-base
[ "$(stat -c %a "$stage")" = 755 ] && [ ! -e /run/marble-halium/hardware-policy ]
echo "copy_prepared=1|output_mode=700|base_mode=755"
