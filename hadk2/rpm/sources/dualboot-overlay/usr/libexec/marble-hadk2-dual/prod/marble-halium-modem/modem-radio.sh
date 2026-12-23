netd_helper=marble-netd-hal
# Sourced by modem-start. Derived from the verified r54 live probe.
[ -x "$root/vendor/bin/hw/qcrilNrd" ] && [ ! -L "$root/vendor/bin/hw/qcrilNrd" ]
for pair in radio:1001 cache:2001 inet:3003 misc:9998 audio:1005 log:1007 readproc:3009 wakelock:3010 oem_2901:2901; do
    [ "$(android /system/bin/id -g "${pair%:*}")" = "${pair#*:}" ]
done
for name in vendor.qcrild vendor.qcrild2; do
    case "$(android /system/bin/getprop "init.svc.$name")" in ''|stopped) ;; *) exit 2 ;; esac
done
grep -Eq ' /data [^ ]+ .* - tmpfs ' "/proc/$guest/mountinfo"
[ -d "$root/data/vendor" ] && [ ! -L "$root/data/vendor" ] && [ ! -L "$root/data/vendor/radio" ]
[ -d "$root/dev/socket" ] && [ ! -L "$root/dev/socket/qcrild" ]
database=$root/vendor/etc/qcril_database/qcrilNr.db
profiles=$base/firmware/modem_pr/mcfg/configs
[ -f "$database" ] && [ ! -L "$database" ] && [ "$(head -c 15 "$database")" = "SQLite format 3" ]
[ -s "$profiles/mcfg_hw/mbn_hw.txt" ] && [ -s "$profiles/mcfg_sw/mbn_sw.txt" ]
stage=$(mktemp -d "$root/dev/.marble-qcril-XXXXXXXX")
stage_path=${stage#"$root"}
suffix=${stage##*-}
slot1=marble-qcril-slot1-$suffix.service
slot2=marble-qcril-slot2-$suffix.service
policy=/vendor/etc/seccomp_policy/qcrilnr@2.0.policy
minijail=/apex/com.android.vndk.v32/lib64/libminijail.so
verify_stock_inputs()
{
    printf '%s  %s\n' \
        7f5b446d78c61b120e30f05a57387b3c7a88cd6c9056845321b4a38544cffd58 "$root$policy" \
        642847ee0879414d00227b436b69f7385ea67f9a73af6e4889fe84f5a26167e9 "$root$minijail" | sha256sum -c -
}
verify_stock_inputs
sh "/usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/prepare-qcril-arm64-policy.sh" "$root$policy" > "$stage/policy"
install -m 0444 "$assets/libminijail.so" "$stage/libminijail.so"
install -m 0755 "$assets/run-radio-with-qrtr" "$stage/launch"
for path in dev/socket/qcrild data/vendor/radio data/vendor/modem_config; do
    [ ! -L "$root/$path" ]
    if [ ! -d "$root/$path" ]; then
        mkdir -m 0755 "$root/$path"
        created_mountpoints="$created_mountpoints $path"
    fi
done
install -d -m 0750 -o 1001 -g 1001 "$stage/socket"
# Stock init creates this directory for slot 1's QtiBus server.
printf '%s  %s\n' cdc8a738aad21af4f6230d62f17689be690c2f2d6f8a67e774d8a014df5305a5 \
    "$root/vendor/lib64/libqcrilNrQtiBus.so" | sha256sum -c -
qmux=dev/socket/qmux_radio
[ ! -L "$root/$qmux" ]
if [ ! -d "$root/$qmux" ]; then
    mkdir -m 0755 "$root/$qmux"
    created_mountpoints="$created_mountpoints $qmux"
fi
install -d -m 2770 -o 1001 -g 1001 "$stage/qmux"
qmux_socket=$stage_path/qmux
install -d -m 0770 -o 1001 -g 1001 "$stage/radio"
install -m 0660 -o 1001 -g 1001 "$database" "$stage/radio/qcrilNr_prebuilt.db"
printf '1\n' > "$stage/radio/prebuilt_db_support"
printf '0\n' > "$stage/radio/db_check_done"
printf '1\n' > "$stage/radio/copy_complete"
chown 1001:1001 "$stage/radio/prebuilt_db_support" "$stage/radio/db_check_done" "$stage/radio/copy_complete"
chmod 0400 "$stage/radio/prebuilt_db_support"
chmod 0660 "$stage/radio/db_check_done" "$stage/radio/copy_complete"
mkdir "$stage/modem_config"
cp -R "$profiles/." "$stage/modem_config/"
chown -R 1001:0 "$stage/modem_config"
find "$stage/modem_config" -type d -exec chmod 0550 {} +
find "$stage/modem_config" -type f -exec chmod 0440 {} +
chmod 0755 "$stage"
chmod 0444 "$stage/policy"
printf 'marble_halium_qcril_state=ready|database=stock-vendor|carrier_profiles=%s|scope=process-private\n' \
    "$(find "$stage/modem_config" -type f | awk 'END {print NR}')"
printf 'marble_halium_qcril_policy=ready|sha256=%s|scope=process-private\n' \
    "$(sha256sum "$stage/policy" | awk '{print $1}')"
printf 'marble_halium_minijail=ready|sha256=%s|scope=process-private\n' \
    "$(sha256sum "$stage/libminijail.so" | awk '{print $1}')"
[ -s "$assets/tipc-imports" ]
tipc_installed=/lib/modules/7.2.8-marble-hadk2/kernel/net/tipc/tipc.ko
[ -f "$tipc_installed" ] && [ ! -L "$tipc_installed" ]
tipc_expected=$(cat "/usr/share/marble-hadk2-dual/modem/tipc-module.sha256")
printf '%s  %s\n' "$tipc_expected" "$tipc_installed" | sha256sum -c -
awk '{print $3}' /proc/kallsyms | LC_ALL=C sort -u > "$base/tipc-live-symbols"
LC_ALL=C comm -23 "$assets/tipc-imports" "$base/tipc-live-symbols" > "$base/tipc-missing-symbols"
[ ! -s "$base/tipc-missing-symbols" ]
if [ ! -d /sys/module/tipc ]; then
    "$bb" insmod "/usr/share/marble-hadk2-dual/modem/tipc.ko"
    tipc_loaded=yes
fi
"$bb" timeout -k 1 5 runuser -u radio -- "$assets/probe-radio-tipc-local"
[ -d /sys/module/tipc ] && [ -z "$(pidof netmgrd || :)" ]
printf '%s  %s\n' "$(cat "$assets/netmgrd-sha256")" "$root/vendor/bin/netmgrd" | sha256sum -c -
for path in dev/socket/netmgr data/vendor/netmgr; do
    [ ! -L "$root/$path" ]
    if [ ! -d "$root/$path" ]; then
        mkdir -m 0755 "$root/$path"
        created_mountpoints="$created_mountpoints $path"
    fi
done
install -d -m 0770 -o 1001 -g 1001 "$stage/netmgr/socket" "$stage/netmgr/state/recovery"
install -m 0660 -o 1001 -g 1001 /dev/null "$stage/netmgr/state/recovery/recovery_info"
chmod 0755 "$stage/netmgr"
install -m 0755 "$assets/run-netmgr-isolated" "$stage/netmgr/launch"
netmgr_unit=marble-qcril-netmgr-$suffix.service
netmgr_socket=$stage_path/netmgr/socket
set -- /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
    "$stage_path/netmgr/launch" "$netmgr_socket" "$stage_path/netmgr/state"
netd_interface='android.system.net.netd@1.1::INetd/default'
if android /system/bin/lshal -i --types=b | grep -Fxq "$netd_interface"; then
    printf '%s\n' 'marble_halium_netd=ready|source=android'
else
    [ -x "$assets/${netd_helper}" ] && [ -c "$root/dev/hwbinder" ]
    netd_unit=marble-qcril-netd-$suffix.service
    systemd-run --quiet --unit="$netd_unit" --collect \
        --property="BindPaths=$root/dev/hwbinder:/dev/hwbinder" \
        --property=NoNewPrivileges=yes \
        --property=TimeoutStopSec=3s "$assets/${netd_helper}" /dev/hwbinder
    netd_ready=no
    for _ in $(seq 1 10); do
        if android /system/bin/lshal -i --types=b | grep -Fxq "$netd_interface"; then
            netd_ready=yes
            break
        fi
        systemctl is-active --quiet "$netd_unit" || break
        sleep 0.5
    done
    if [ "$netd_ready" != yes ]; then
        printf '%s\n' 'marble_halium_netd=blocked|reason=registration' >&2
        exit 1
    fi
    printf '%s\n' 'marble_halium_netd=ready|source=v9'
fi
# Cap the stock endpoint-pair retry loop at one attempt. r55 supplies the
# embedded IPA ioctls in the kernel. Keep the r54 bounded fallback until
# cold boot with the unmodified vendor executable has been verified.
netmgr_exec=$stage/netmgr/netmgrd
install -m 0755 "$root/vendor/bin/netmgrd" "$netmgr_exec"
printf '\067\000\200\122' |
    dd of="$netmgr_exec" bs=1 seek="$((0xfb3f8))" conv=notrunc 2>/dev/null
printf '%s  %s\n' 17411d959910ad609cd5e53b8080e938dafa296387c3bf8d50895451b64302dd \
    "$netmgr_exec" | sha256sum -c -
set -- "$@" --binary "${netmgr_exec#"$root"}"
read -r netmgr_started _ </proc/uptime
systemd-run --quiet --unit="$netmgr_unit" --collect \
    --property=NoNewPrivileges=yes \
    --property='CapabilityBoundingSet=CAP_CHOWN CAP_DAC_OVERRIDE CAP_DAC_READ_SEARCH CAP_FOWNER CAP_FSETID CAP_KILL CAP_SETGID CAP_SETUID CAP_SETPCAP CAP_NET_BIND_SERVICE CAP_NET_ADMIN CAP_NET_RAW CAP_IPC_LOCK CAP_SYS_ADMIN CAP_SYS_CHROOT CAP_SYS_PTRACE CAP_SYS_NICE CAP_SYS_RESOURCE CAP_BLOCK_SUSPEND' \
    --property=StandardOutput=journal --property=StandardError=journal \
    --property=TimeoutStopSec=3s --property=LimitCORE=0 \
    "$@"
for _ in $(seq 1 25); do
    systemctl is-active --quiet "$netmgr_unit"
    [ ! -S "$stage/netmgr/socket/netmgr_connect_socket" ] || break
    sleep 0.2
done
read -r netmgr_checked _ </proc/uptime
netmgr_startup=slow
if [ -S "$stage/netmgr/socket/netmgr_connect_socket" ] &&
    awk -v start="$netmgr_started" -v end="$netmgr_checked" 'BEGIN {exit !(end-start < 5)}'; then
    netmgr_startup=ready
fi
LC_ALL=C awk -v state="$netmgr_startup" -v start="$netmgr_started" -v end="$netmgr_checked" \
    'BEGIN {printf "marble_halium_netmgr_startup=%s|elapsed_seconds=%.2f\n", state, end-start}'
[ "$netmgr_startup" = ready ]
netmgr_pid=$(pidof netmgrd || :)
case "$netmgr_pid" in ''|*[!0-9]*) exit 1 ;; esac
[ "$(stat -Lc '%d:%i' "/proc/$netmgr_pid/exe")" = \
    "$(stat -Lc '%d:%i' "${netmgr_exec:-$root/vendor/bin/netmgrd}")" ]
[ "$(readlink "/proc/$netmgr_pid/ns/net")" != "$(readlink "/proc/$guest/ns/net")" ]
[ "$(readlink "/proc/$netmgr_pid/ns/net")" = "$(readlink /proc/1/ns/net)" ]
grep -Eq '^NoNewPrivs:[[:space:]]+1$' "/proc/$netmgr_pid/status"
printf 'marble_halium_netmgr=started|pid=%s|scope=host-network|qrtr=native\n' "$netmgr_pid"
# Opening the mainline IPA lower link enables its TX and RX endpoints.
# Keep circuit-switched registration available if the packet path fails.
if ip link set dev rmnet_ipa0 up; then
    printf '%s\n' 'marble_halium_ipa_link=ready|interface=rmnet_ipa0'
else
    printf '%s\n' 'marble_halium_ipa_link=blocked|interface=rmnet_ipa0' >&2
fi
set -- --netmgr-socket "$netmgr_socket" --xfrm --qmux-socket "$qmux_socket"
systemd-run --no-block --collect --unit="$slot1" \
    --property=StandardOutput=journal --property=StandardError=journal \
    /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
    "$stage_path/launch" "$stage_path/policy" "$stage_path/libminijail.so" "$stage_path/socket" \
    "$stage_path/radio" "$stage_path/modem_config" "$@"
for _ in $(seq 1 45); do
    if [ -S "$stage/socket/rild0" ] &&
        { [ -z "$qmux_socket" ] || [ -S "$stage/qmux/ril_ipc" ]; }; then break; fi
    if systemctl is-failed --quiet "$slot1"; then exit 1; fi
    sleep 1
done
if [ ! -S "$stage/socket/rild0" ]; then
    printf '%s\n' 'marble_halium_qcril=blocked|reason=primary-socket-not-ready' >&2
    exit 1
fi
printf '%s\n' 'marble_halium_qcril_primary_socket=ready'
if [ -n "$qmux_socket" ]; then
    if [ ! -S "$stage/qmux/ril_ipc" ]; then
        printf '%s\n' 'marble_halium_qcril_qtibus=blocked|reason=no-stock-server-socket' >&2
        exit 1
    fi
    printf '%s\n' 'marble_halium_qcril_qtibus=ready|socket=/dev/socket/qmux_radio/ril_ipc'
fi
systemd-run --no-block --collect --unit="$slot2" \
    --property=StandardOutput=journal --property=StandardError=journal \
    /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
    "$stage_path/launch" "$stage_path/policy" "$stage_path/libminijail.so" "$stage_path/socket" \
    "$stage_path/radio" "$stage_path/modem_config" "$@" 2
radio1='android.hardware.radio@1.6::IRadio/slot1'
radio2='android.hardware.radio@1.6::IRadio/slot2'
for _ in $(seq 1 18); do
    android /system/bin/lshal -i --types=b > "$base/radio-interfaces" 2>/dev/null || :
    if grep -Fxq "$radio1" "$base/radio-interfaces" && grep -Fxq "$radio2" "$base/radio-interfaces"; then break; fi
    sleep 2
done
grep -Ei '^android.hardware.radio@|^vendor.qti.hardware.radio@|^vendor.qti.hardware.radio\.' "$base/radio-interfaces" | sort -u || :
android /system/bin/service list | grep -E 'android.hardware.radio|vendor.qti.hardware.radio' || :
if ! grep -Fxq "$radio1" "$base/radio-interfaces" || ! grep -Fxq "$radio2" "$base/radio-interfaces"; then
    printf '%s\n' 'marble_halium_qcril=blocked|reason=stock-hidl-registration' >&2
    exit 1
fi
stock_elf=$(stat -Lc '%d:%i' "$root/vendor/bin/hw/qcrilNrd")
rebuilt_inode=$(stat -Lc '%i' "$stage/libminijail.so")
rebuilt_elf=$(stat -Lc '%d:%i' "$stage/libminijail.so")
for unit in "$slot1" "$slot2"; do
    cg=$(systemctl show -p ControlGroup --value "$unit")
    [ -n "$cg" ] && systemctl is-active --quiet "$unit"
    matched=
    for pid in $(pidof qcrilNrd || :); do
        awk -F: -v cg="$cg" '$3 == cg {ok=1} END {exit !ok}' "/proc/$pid/cgroup" || continue
        matched=$pid
        break
    done
    if [ -z "$matched" ]; then
        printf 'marble_halium_qcril=blocked|reason=missing-unit-pid|unit=%s\n' "$unit" >&2
        exit 1
    fi
    live=/proc/$matched
    if [ "$(stat -Lc '%d:%i' "$live/exe")" != "$stock_elf" ] ||
        ! awk '
            /^Uid:/ {uid=($2 == 1001 && $3 == 1001 && $4 == 1001 && $5 == 1001)}
            /^NoNewPrivs:/ {nnp=($2 == 1)}
            /^Seccomp:/ {mode=($2 == 2)}
            /^Seccomp_filters:/ {filters=($2 >= 2)}
            END {exit !(uid && nnp && mode && filters)}
        ' "$live/status"; then
        printf 'marble_halium_qcril=blocked|reason=process-identity-or-sandbox|unit=%s\n' "$unit" >&2
        exit 1
    fi
    if [ "$(stat -Lc '%d:%i' "$live/root$minijail")" != "$rebuilt_elf" ] ||
        ! awk -v inode="$rebuilt_inode" '$5 == inode && /\/libminijail\.so$/ {ok=1} END {exit !ok}' "$live/maps" ||
        ! awk -v policy="$policy" '
            $6 ~ /^ro(,|$)/ {
                if ($5 == policy) p=1
                if ($5 ~ /\/lib64\/libminijail\.so$/) j=1
                if ($5 == "/data/vendor/modem_config") c=1
            }
            $5 == "/data/vendor/radio" && $6 ~ /^rw(,|$)/ {r=1}
            END {exit !(p && j && c && r)}
        ' "$live/mountinfo" ||
        [ "$(readlink "$live/ns/mnt")" = "$(readlink "/proc/$guest/ns/mnt")" ] ||
        [ "$(readlink "$live/ns/net")" != "$(readlink /proc/1/ns/net)" ]; then
        printf 'marble_halium_qcril=blocked|reason=isolated-prerequisites|unit=%s\n' "$unit" >&2
        exit 1
    fi
    if [ -n "$netmgr_socket" ]; then
        [ "$(stat -Lc '%d:%i' "$live/root/dev/socket/qmux_radio/ril_ipc")" = \
            "$(stat -Lc '%d:%i' "$stage/qmux/ril_ipc")" ]
        slot=2
        if [ "$unit" = "$slot1" ]; then slot=1; fi
        xfrm_marker="marble_halium_qcril_xfrm=ready|slot=$slot|uid=1001"
        if ! journalctl -b -u "$unit" --no-pager -o cat | grep -Fxq "$xfrm_marker"; then
            printf 'marble_halium_qcril=blocked|reason=xfrm-listener|slot=%s\n' "$slot" >&2
            exit 1
        fi
        printf '%s\n' "$xfrm_marker"
    fi
    printf 'marble_halium_qcril_slot=ready|pid=%s|seccomp=filter|prerequisites=read-only\n' "$matched"
    if [ "$unit" = "$slot1" ]; then
        primary_pid=$matched
    else
        secondary_pid=$matched
    fi
done
