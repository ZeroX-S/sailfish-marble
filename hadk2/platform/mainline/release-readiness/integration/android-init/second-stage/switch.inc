# Root is on the disposable top layer created by readonly_source newer.
# The mounted lower tree keeps the full fresh installation. Use the packaged
# target RPM with its own trigger policy and no running system manager.
policy_state(){
 kind=$1
 delta=$2
 digest=$3
 db -qa --qf "$qf" > "$o/switch-all"
 sort "$o/switch-all" > "$o/switch.tsv"
 cmp "$o/switch.tsv" "$base/$delta.tsv" ||exit 81
 [ "$(db -q --qf '%{SHA1HEADER}' "$rules")" = "$digest" ] ||exit 82
 [ ! -e "$r/run/systemd" ] && [ ! -e "$r/dev/block" ] && [ ! -e "$r/run/marble-hardware" ] ||exit 83
 (cd "$r";"$bb" sha256sum -s -c "$base/$delta.digests") ||exit 84
 db -V "$rules" "$temperature" "$als" "$usb" libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl >"$o/switch-verify"
 [ ! -s "$o/switch-verify" ]
 [ -z "$(find "$r/etc" \( -name '*.rpmnew' -o -name '*.rpmsave' \) -print -quit)" ]
 [ -z "$(find "$r/usr/share/marble-init-policy" "$r/usr/libexec/marble-policy-launch" -name '*.so*' -print -quit)" ]
 (cd "$r/usr/libexec/marble-policy-launch"; "$bb" sha256sum -s -c launcher.sha256)
 (cd "$r/usr/share/marble-init-policy"; "$bb" sha256sum -s -c SHA256SUMS)
 printf '\n'
 echo "switch=$kind|entries=$(wc -l <"$o/switch.tsv")|all=$(sha256sum "$o/switch.tsv"|cut -d' ' -f1)|policy=$digest|paths=$(wc -l < "$base/$delta.digests")|verify=10|config_leftovers=0"
}
latest=/packages/e998c19d07358c5dffc91b8388065e1e684573143413fbd7d180c2e4bf318dd3.rpm
prior=/previous/policy9.rpm
v9header=00873763aa7a0df39ec6e035c813dcc2fb1f0ceb
v10header=f8c1d43a0075f52c2e2573438ec1794a1eea523b
[ "$(findmnt -nr -o FSTYPE --mountpoint "$r")" = overlay ]
policy_state new installed "$v10header"
db -U --test --oldpackage "$prior"
db -U --oldpackage "$prior"
policy_state previous nine "$v9header"
db -U --test "$latest"
db -U "$latest"
policy_state upgrade installed "$v10header"
db -U --test --oldpackage "$prior"
db -U --oldpackage "$prior"
policy_state rollback nine "$v9header"
db -U --test "$latest"
db -U "$latest"
policy_state final installed "$v10header"
echo "package_transition=10,9,10,9,10|normal_triggers=1|script_bypass=0|candidate_boot=0"
