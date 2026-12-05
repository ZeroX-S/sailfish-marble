#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
bundle=/opt/marble-polish
backup=/var/lib/marble-efs-approved-backup
shadow=/run/marble-p3-efs
data=/var/lib/marble-polish-fixture
release=5.10.245-gki-g992742f9cdcc
units=/etc/systemd/system
finish() {
    rc=$?
    echo "polish_guest_exit=$rc"
    if [ "$rc" -ne 0 ]; then journalctl -b --no-pager -n 85 || :; fi
    systemctl --force poweroff
}
trap finish 0

check_graphics() {
    sha256sum -cs /worker9a/graphics.sha256
    while read -r path expected; do
        [ "$(readlink "$path")" = "$expected" ] || return 1
    done < /worker9a/graphics-links.txt
}
assert_enabled() { [ "$(systemctl is-enabled "$1")" = enabled ]; }
assert_active() { systemctl is-active --quiet "$1"; }

case "$1" in
seed)
    cat /etc/os-release
    uname -r
    mkdir -p "$data"
    cat /proc/sys/kernel/random/boot_id > "$data/seed-id"
    sh "$bundle/install-polish.sh" --dry-run
    [ ! -e /var/lib/marble-polish-v1 ]
    [ ! -e "$units/marble-efs-shadow.service" ]
    [ ! -e "$units/marble-cpu-governor.service" ]
    cp -a "$bundle" /run/polish-tampered
    echo '# tampered test file' >> /run/polish-tampered/payload/etc/systemd/system/marble-cpu-governor.service
    if sh /run/polish-tampered/install-polish.sh --dry-run power; then exit 1; fi
    rm -r /run/polish-tampered
    mkdir /run/polish-fail-once
    cat > /run/polish-fail-once/systemctl <<'SCRIPT'
#!/bin/sh
if [ "$1" = daemon-reload ] && [ ! -e /run/polish-fail-once/injected ]; then
    touch /run/polish-fail-once/injected
    echo 'polish_fixture=forced_daemon_reload_failure' >&2
    exit 1
fi
exec /usr/bin/systemctl "$@"
SCRIPT
    chmod 0755 /run/polish-fail-once/systemctl
    if PATH="/run/polish-fail-once:$PATH" sh "$bundle/install-polish.sh" --apply power; then exit 1; fi
    [ -e /run/polish-fail-once/injected ]
    [ ! -e /var/lib/marble-polish-v1 ]
    [ ! -e "$units/marble-cpu-governor.service" ]
    [ ! -e "$units/multi-user.target.wants/marble-cpu-governor.service" ]
    [ ! -e /usr/libexec/marble-power/cpu-governor ]
    echo 'polish_install_failure_recovery=passed'
    (cd "$backup"; sha256sum -c SHA256SUMS)
    cp -a "$backup/SHA256SUMS" "$data/approved-manifest"
    sha256sum /etc/ofono/main.conf /etc/modules-load.d/95-marble-peripherals.conf \
        /usr/libexec/marble-modem/efs-shadow /usr/libexec/marble-modem/seed-modem-rfs > "$data/base-files"
    rpm -qa | sort > "$data/rpms"
    check_graphics
    rpm -V sailjail sailjail-permissions firejail
    rpm -qp --provides "$bundle"/rpms/*.rpm
    rpm -qp --requires "$bundle"/rpms/*.rpm
    rpm -qpl "$bundle"/rpms/*.rpm | grep -Fx '(contains no files)'
    systemctl show ofono.service -p FragmentPath -p After -p BindPaths
    sh "$bundle/install-polish.sh" --apply all
    if sh "$bundle/install-polish.sh" --apply all; then exit 1; fi
    sh "$bundle/rollback-polish.sh" --dry-run
    check_graphics
    systemctl --version | head -1
    for unit in marble-cpu-governor marble-efs-shadow marble-modem-prepare \
        marble-radio-hal marble-netd-hal marble-volte-trial ofono; do
        systemctl cat "$unit.service" >/dev/null
        [ "$(systemctl show -p LoadState "$unit.service")" = LoadState=loaded ]
    done
    journalctl -b _PID=1 -o cat --no-pager > "$data/verify.log"
    if grep -E 'marble-.*(Unknown lvalue|Failed to parse|ordering cycle)' "$data/verify.log"; then
        exit 1
    fi
    echo 'polish_seed=passed'
    ;;
boot)
    ! cmp -s /proc/sys/kernel/random/boot_id "$data/seed-id"
    for name in marble-cpu-governor marble-efs-shadow marble-radio-hal marble-netd-hal marble-volte-trial ofono; do
        assert_enabled "$name.service"
        assert_active "$name.service"
    done
    assert_active marble-modem-prepare.service
    journalctl -b -u marble-modem-prepare -o cat --no-pager | grep -Fx 'fixture_modem_prepare=ordered-after-efs'
    journalctl -b -u marble-cpu-governor -o cat --no-pager | grep -Fx 'marble_cpu_cpufreq=unavailable'
    gdbus call --system --dest org.ofono --object-path / --method org.ofono.Manager.GetModems
    grep -Fx 'AutoSelectDataSim=once' /etc/ofono/main.conf
    grep -Fx 'FixtureKeep=true' /etc/ofono/main.conf
    grep -Fx 'fixture_existing_module' /etc/modules-load.d/95-marble-peripherals.conf
    grep -Fx 'qcom-i2c-pmic' /etc/modules-load.d/95-marble-peripherals.conf
    grep -Fx 'qcom_pm8008-regulator' /etc/modules-load.d/95-marble-peripherals.conf
    cmp "$shadow/boot-id" /proc/sys/kernel/random/boot_id
    [ "$(findmnt -n -o FSTYPE -T "$shadow")" = tmpfs ]
    [ "$(stat -c %a "$shadow/modem_fs1")" = 400 ]
    cmp "$backup/modemst1" "$shadow/modem_fs1"
    grep -Fx 'synthetic-rfs' "$shadow/rfs/rfs/msm/mpss/probe"
    printf 'volatile-write\n' > "$shadow/rfs/rfs/msm/mpss/probe"
    (cd "$backup"; sha256sum -c SHA256SUMS)
    echo 'polish_radio_cold_boot=passed|qualcomm-hardware=fixture'

    systemctl stop marble-radio-hal marble-mss marble-modem-prepare marble-efs-shadow
    [ ! -e "$shadow" ]
    # The real production hardware check must refuse an ordinary virt machine.
    if /usr/libexec/marble-modem/efs-shadow assert-offline "$backup"; then exit 1; fi
    mv "$backup/COMPLETE" "$backup/saved"
    if systemctl start marble-efs-shadow; then exit 1; fi
    [ ! -e "$shadow" ]
    mv "$backup/saved" "$backup/COMPLETE"
    mv "$backup/SHA256SUMS" "$backup/saved"
    if systemctl start marble-efs-shadow; then exit 1; fi
    [ ! -e "$shadow" ]
    mv "$backup/saved" "$backup/SHA256SUMS"
    cp "$backup/persist" /run/fixture-persist
    printf 'corruption' | dd of="$backup/persist" bs=1 count=10 conv=notrunc status=none
    if systemctl start marble-modem-prepare; then exit 1; fi
    [ ! -e "$shadow" ]
    cp /run/fixture-persist "$backup/persist"
    printf '%064d  /etc/os-release\n' 0 >> "$backup/SHA256SUMS"
    if systemctl start marble-efs-shadow; then exit 1; fi
    [ ! -e "$shadow" ]
    cp "$data/approved-manifest" "$backup/SHA256SUMS"
    rm "$backup/fsc"
    ln -s modemst1 "$backup/fsc"
    if systemctl start marble-efs-shadow; then exit 1; fi
    [ ! -e "$shadow" ]
    rm "$backup/fsc"
    printf 'synthetic-image:fsc\n' > "$backup/fsc"
    chmod 0400 "$backup/fsc"
    printf 'valid-hash-but-invalid-ext4\n' > "$backup/persist"
    (cd "$backup"; sha256sum modemst1 modemst2 fsg fsc persist > SHA256SUMS)
    if systemctl start marble-efs-shadow; then exit 1; fi
    [ ! -e "$shadow" ]
    cp /run/fixture-persist "$backup/persist"
    cp "$data/approved-manifest" "$backup/SHA256SUMS"
    systemctl reset-failed marble-efs-shadow marble-modem-prepare || :
    systemctl start marble-efs-shadow
    cmp "$shadow/boot-id" /proc/sys/kernel/random/boot_id
    grep -Fx 'synthetic-rfs' "$shadow/rfs/rfs/msm/mpss/probe"
    systemctl stop marble-efs-shadow
    echo 'polish_efs_rejections_and_retry=passed'

    sys=/run/polish-test-sys
    cpu=$sys/devices/system/cpu/cpufreq
    soc=$sys/devices/soc0
    mkdir -p "$soc" "$units/marble-cpu-governor.service.d"
    echo 591 > "$soc/soc_id"
    echo 0x82 > "$soc/chip_family"
    for id in 0 4 7; do
        p=$cpu/policy$id
        mkdir -p "$p/walt"
        for attr in down_rate_limit_us up_rate_limit_us hispeed_freq pl rtg_boost_freq; do
            echo -1 > "$p/walt/$attr"
        done
        echo performance > "$p/scaling_governor"
        echo 300000 > "$p/scaling_min_freq"
        echo 1804800 > "$p/scaling_max_freq"
        echo 'performance walt schedutil' > "$p/scaling_available_governors"
    done
    echo 'performance schedutil' > "$cpu/policy7/scaling_available_governors"
    cat > "$units/marble-cpu-governor.service.d/90-fixture.conf" <<UNIT
[Service]
ExecStart=
ExecStart=/usr/libexec/marble-power/cpu-governor $sys
UNIT
    systemctl daemon-reload
    systemctl restart marble-cpu-governor
    grep -Fx walt "$cpu/policy0/scaling_governor"
    grep -Fx walt "$cpu/policy4/scaling_governor"
    grep -Fx schedutil "$cpu/policy7/scaling_governor"
    grep -Fx 556800 "$cpu/policy0/scaling_min_freq"
    grep -Fx 1228800 "$cpu/policy0/walt/hispeed_freq"
    grep -Fx 1555200 "$cpu/policy4/walt/hispeed_freq"
    grep -Fx 768000 "$cpu/policy4/walt/rtg_boost_freq"
    echo 'performance walt schedutil' > "$cpu/policy7/scaling_available_governors"
    echo 510000 > "$cpu/policy0/scaling_max_freq"
    echo 400000 > "$cpu/policy0/scaling_min_freq"
    systemctl restart marble-cpu-governor
    grep -Fx 400000 "$cpu/policy0/scaling_min_freq"
    grep -Fx 510000 "$cpu/policy0/scaling_max_freq"
    grep -Fx 1651200 "$cpu/policy7/walt/hispeed_freq"
    for id in 0 4 7; do
        grep -Fx 0 "$cpu/policy$id/walt/up_rate_limit_us"
        grep -Fx 0 "$cpu/policy$id/walt/down_rate_limit_us"
        grep -Fx 1 "$cpu/policy$id/walt/pl"
    done
    echo 0x74 > "$soc/chip_family"
    echo 1.0 > "$soc/revision"
    systemctl restart marble-cpu-governor
    grep -Fx 1190400 "$cpu/policy0/walt/hispeed_freq"
    grep -Fx 1497600 "$cpu/policy4/walt/hispeed_freq"
    grep -Fx 1536000 "$cpu/policy7/walt/hispeed_freq"
    echo 'polish_cpu_fixture=passed|cape,taro,schedutil,thermal-cap'

    modprobe --show-depends ir-spi
    modprobe ir-spi
    grep '^ir_spi ' /proc/modules
    [ ! -e /dev/lirc0 ]
    [ ! -d /sys/module/videocc_waipio ] && [ ! -d /sys/module/msm_video ]
    modprobe -r ir-spi
    echo 'polish_ir_load=passed|physical-transmitter=absent'

    /bin/sh -c '
        set -eu
        install -d -o 100000 -g 100000 /run/user/100000 /run/user/100000/dbus
        mkdir -p /run/systemd/boot-status
        printf "BOOTSTATE=USER\nSESSION_TARGET=basic.target\n" > /run/systemd/boot-status/bootstate
        systemctl start systemd-logind systemd-user-sessions
        systemctl start --no-block marble-test-login.service
        for i in $(seq 1 15); do
            loginctl list-sessions --no-legend | grep -q defaultuser && break
            sleep 1
        done
        as_user() {
            /usr/local/libexec/run-as-sailfish /usr/bin/env HOME=/home/defaultuser USER=defaultuser \
                XDG_RUNTIME_DIR=/run/user/100000 \
                DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
        }
        as_user systemctl --user start dbus.socket
        systemctl start sailjaild
        gdbus call --system --dest org.sailfishos.sailjaild1 --object-path /org/sailfishos/sailjaild1 \
            --method org.sailfishos.sailjaild1.SetLaunchAllowed 100000 marble-polish-sandbox-check 1
        as_user sailjail -v -p marble-polish-sandbox-check -- /usr/bin/marble-polish-sandbox-check
    '
    rpm -V sailjail sailjail-permissions firejail
    check_graphics
    # Simulate local drift and require rollback to leave the differing file intact.
    changed=$units/marble-cpu-governor.service
    cp -a "$changed" /run/installed-governor.service
    echo '# fixture local change' >> "$changed"
    if sh "$bundle/rollback-polish.sh" --dry-run; then exit 1; fi
    if sh "$bundle/rollback-polish.sh" --apply; then exit 1; fi
    grep -Fx '# fixture local change' "$changed"
    cp -a /run/installed-governor.service "$changed"
    rm -r "$units/marble-cpu-governor.service.d"
    systemctl daemon-reload
    systemctl stop marble-cpu-governor
    sh "$bundle/rollback-polish.sh" --apply
    [ ! -e /var/lib/marble-polish-v1 ]
    [ ! -e "$units/marble-cpu-governor.service" ]
    [ ! -e "$units/marble-efs-shadow.service" ]
    [ ! -e "$units/multi-user.target.wants/ofono.service" ]
    [ ! -e "$units/multi-user.target.wants/marble-radio-hal.service" ]
    [ -L "$units/marble-radio-hal.service.wants/marble-netd-hal.service" ]
    [ ! -e "/lib/modules/$release/extra/marble/ir-spi.ko" ]
    [ ! -e /etc/udev/rules.d/80-marble-ir.rules ]
    sha256sum -c "$data/base-files"
    (cd "$backup"; sha256sum -c SHA256SUMS)
    rpm -qa | sort > /run/rpms-after
    cmp "$data/rpms" /run/rpms-after
    rpm -V sailjail sailjail-permissions firejail
    check_graphics
    echo 'MARBLE_POLISH_QEMU_PASS'
    ;;
*) exit 2 ;;
esac
