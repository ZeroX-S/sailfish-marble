# After validating the inner rule compiler, exercise the exact published
# wrapper from the new RPM with the overlay-specific nested checksums.
mkdir -p "$view/proc" "$w/try/defs"
cp "$base/cmdline" "$view/proc/cmdline"
[ "$(sha256sum "$view/proc/cmdline"|cut -c1-64)" = 1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed ]
chmod 755 "$view/run/marble-halium"
launcher=$system/usr/libexec/marble-policy-launch
(cd "$launcher"; "$bb" sha256sum -s -c launcher.sha256)
echo "WRAPPER_PIN  $launcher/prepare.sh"|"$bb" sha256sum -s -c -
[ "$(wc -l < "$pkg/candidate.sha256")" = 41 ]
[ "$(find "$copy" -type f |wc -l)" = 221 ]
[ ! -e "$copy/dev" ] && [ ! -e "$view/sys" ] && [ ! -e "$view/home" ]
scoped(){
 "$bb" timeout -k 2 25 /usr/bin/unshare --mount --net --ipc --uts --propagation private --fork --kill-child "$@"
}
scoped /bin/sh "$launcher/prepare.sh" --view-stage "$view"
[ "$(wc -l < "$out/android.conf")" = "$(( $(wc -l < "$cfg") + 42 ))" ]
echo "51581aff72a238e9daee47d03c98910c92b16ba5e10f7fbc18fcafe581a15175  $out/health-capacity.so"|"$bb" sha256sum -s -c -
echo "90fa6cb0cf39733673e0c1b27929cc51bb7dd8d95601cebb3e42e1bf286c9fa2  $out/android.conf"|"$bb" sha256sum -s -c -
[ "$(lxc-info -n mbl-isolated-check -P "$w/defs" --rcfile="$out/android.conf" -s -H)" = STOPPED ]
echo "outer_config=$(sha256sum "$out/android.conf"|cut -c1-64)|entries=42|parser=STOPPED|production_launch=0"
scoped /bin/sh "$base/runtime.sh" "$base"
scoped /bin/sh "$launcher/prepare.sh" --view-withdraw "$view"
[ ! -e "$out" ] && [ ! -L "$out" ]
[ -z "$(find "$view" -name '.hardware.*' -print -quit)" ]
echo "796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08  $copy/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so"|"$bb" sha256sum -s -c -
cmp "$cfg" /run/marble-halium/android.conf
[ ! -e /run/marble-halium/hardware-policy ]
echo 'selected_rollback=verified|originals=221|private_mounts=0|android_execution=0'
