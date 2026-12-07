# Sourced by the HVF guest audit after the stock user and D-Bus session start.
v8_expect_environment() {
    for value in SOUP_FORCE_HTTP1=1 MESA_VK_WSI_DEBUG=sw GALLIUM_DRIVER=zink \
        MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_DRIVERS_PATH=/marble-gpu/lib/dri \
        VK_DRIVER_FILES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json \
        VK_ICD_FILENAMES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json \
        QSG_RENDER_LOOP=threaded QT_QPA_GENERIC_PLUGINS=marblecoveralpha; do
        grep -Fx "$value" "$1"
    done
}

v8_expect_environment /run/marble-qemu-user-environment
echo 'marble_v8_manager_environment=pass|uid=100000|http1=1|graphics=8'
as_user env -i HOME=/home/defaultuser USER=defaultuser PATH=/usr/bin:/bin \
    /bin/sh -lc 'test "$SOUP_FORCE_HTTP1" = 1'
echo 'marble_v8_login_environment=pass|http1=1'

jail_log=/run/marble-v8-sailjail.log
as_user sailjail --dry-run -p marble-qemu-sandbox -- /usr/bin/marble-qemu-sandbox --check-env \
    > "$jail_log.profile" 2>&1 || { cat "$jail_log.profile"; exit 1; }
grep -F -- '--profile=/etc/sailjail/permissions/Base.permission' "$jail_log.profile"
if grep -F 'marble-wayland-client.inc' "$jail_log.profile"; then exit 1; fi
as_user systemd-run --user --wait --pipe --unit=marble-hvf-sandbox-environment \
    /usr/bin/sailjail -v --output=stdout -p marble-qemu-sandbox -- /usr/bin/marble-qemu-sandbox --check-env \
    > "$jail_log" 2>&1 || {
        cat "$jail_log"
        journalctl -b _SYSTEMD_USER_UNIT=marble-hvf-sandbox-environment.service --no-pager -o cat || :
        exit 1
    }
cat "$jail_log"
grep -Fx 'marble_v8_sailjail_environment=pass|stock-Base.permission|http1=1|graphics=8' "$jail_log"

as_user systemctl --user start booster-generic.service
booster_pid=$(as_user systemctl --user show -p MainPID --value booster-generic.service)
test "$booster_pid" -gt 0
test "$(readlink "/proc/$booster_pid/exe")" = /usr/libexec/mapplauncherd/booster-generic
tr '\000' '\n' < "/proc/$booster_pid/environ" > /run/marble-v8-booster-environment
v8_expect_environment /run/marble-v8-booster-environment
rm /run/marble-v8-booster-environment
echo 'marble_v8_booster_environment=pass|stock-booster-generic|http1=1|graphics=8'

lipstick_environment=$(as_user systemctl --user show -p Environment --value lipstick.service)
for value in QT_QPA_PLATFORM=eglfs QT_QPA_EGLFS_INTEGRATION=eglfs_kms EGL_PLATFORM=drm; do
    printf '%s\n' "$lipstick_environment" | tr ' ' '\n' | grep -Fx "$value"
done
lipstick_unset=$(as_user systemctl --user show -p UnsetEnvironment --value lipstick.service)
printf '%s\n' "$lipstick_unset" | tr ' ' '\n' | grep -Fx MESA_VK_WSI_DEBUG
echo 'marble_v8_lipstick_environment=pass|EGL_PLATFORM=drm|eglfs_kms|wsi=unset|headless'

systemctl is-active --quiet connman.service
connman_properties=$(gdbus call --system --dest net.connman --object-path / \
    --method net.connman.Manager.GetProperties)
printf '%s\n' "$connman_properties" | grep -F "'Ipv4StatusUrl': <'http://connect.rom.miui.com/generate_204'>"
printf '%s\n' "$connman_properties" | grep -F "'Ipv6StatusUrl': <'http://connectivitycheck.platform.hicloud.com/generate_204'>"
connman_pid=$(systemctl show -p MainPID --value connman.service)
test "$connman_pid" -gt 0
journalctl -b -u connman.service --no-pager -o cat > /run/marble-v8-connman.log
if grep -Ei 'configuration (file|option).*(invalid|unknown|error)|unknown (key|option)|((parse|parsing|load|loading|invalid|unknown|failed to read configs).*main[.]conf)|(main[.]conf.*(invalid|failed|error))' \
    /run/marble-v8-connman.log; then exit 1; fi
echo 'marble_v8_connman_parse=pass|connmand=active|D-Bus=responsive|config-errors=0'

geo_socket=marble-geoclue-bridge.socket
geo_worker=marble-geoclue@100000.service
geo_user=geoclue-providers-hybris.service
geo_name=org.freedesktop.Geoclue.Providers.Hybris
geo_path=/org/freedesktop/Geoclue/Providers/Hybris

v8_zero_failed() {
    systemctl --failed --no-legend --no-pager > /run/marble-v8-system-failed
    as_user systemctl --user --failed --no-legend --no-pager > /run/marble-v8-user-failed
    cat /run/marble-v8-system-failed /run/marble-v8-user-failed
    test ! -s /run/marble-v8-system-failed && test ! -s /run/marble-v8-user-failed
}

v8_geo_idle() {
    test "$(systemctl show -p SubState --value "$geo_worker")" = dead &&
        test "$(as_user systemctl --user show -p SubState --value "$geo_user")" = dead
}

v8_geo_wait_idle() {
    remaining=$1
    until v8_geo_idle; do
        test "$remaining" -gt 0 || return 1
        remaining=$((remaining - 1))
        sleep 1
    done
    # The old systemd managers discard ExecMainStatus when they collect a dead
    # unit. Record the actual result inside ExecStopPost before that happens.
    for service in worker user; do
        exits="/run/user/100000/marble-hvf-geoclue-$service-exits"
        printf 'geoclue_%s_exits:\n' "$service"
        cat "$exits"
        test "$(wc -l < "$exits" | tr -d ' ')" = "$2"
        if grep -vx 'success,exited,0' "$exits"; then return 1; fi
    done
    v8_zero_failed
}

v8_geo_call() {
    as_user busctl --user --timeout=15s call "$geo_name" "$geo_path" org.freedesktop.Geoclue GetStatus |
        grep -Fx 'i 3'
}

v8_geo_owner() {
    systemctl is-active --quiet "$geo_worker"
    as_user systemctl --user is-active --quiet "$geo_user"
    worker_pid=$(systemctl show -p MainPID --value "$geo_worker")
    helper_pid=$(as_user systemctl --user show -p MainPID --value "$geo_user")
    test "$worker_pid" -gt 0 && test "$helper_pid" -gt 0 && test "$worker_pid" != "$helper_pid"
    test "$(readlink "/proc/$helper_pid/exe")" = /usr/libexec/marble-geoclue/bridge
    as_user busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
        org.freedesktop.DBus GetConnectionUnixProcessID s "$geo_name" | grep -Fx "u $worker_pid"
}

test "$(systemctl is-enabled "$geo_socket")" = enabled
test "$(systemctl show -p SubState --value "$geo_socket")" = listening
test "$(stat -c '%a:%U:%G' /run/marble-geoclue/bridge.sock)" = 660:root:users
test "$(as_user systemctl --user show -p Type --value "$geo_user")" = dbus
test "$(as_user systemctl --user show -p BusName --value "$geo_user")" = "$geo_name"
v8_geo_idle
test "$(systemctl show -p ExecMainStartTimestampMonotonic --value "$geo_worker")" = 0
test "$(as_user systemctl --user show -p ExecMainStartTimestampMonotonic --value "$geo_user")" = 0
v8_zero_failed
echo 'marble_v8_geoclue_idle_boot=pass|socket=listening|system-and-user=never-started|failed=0,0'

reject_status=0
/usr/local/libexec/marble-busybox timeout 5 /usr/libexec/marble-geoclue/bridge || reject_status=$?
printf 'geoclue_root_probe_status=%s\n' "$reject_status"
test "$reject_status" -eq 1
test "$(systemctl show -p ExecMainStartTimestampMonotonic --value "$geo_worker")" = 0
echo 'marble_v8_geoclue_peer_uid=pass|root-rejected|uid-100000-allowed-by-session-test'

# Attach the mock only after idle boot and the stock RPM checks. Keep Telephony
# from starting against the mock radio and changing the packaged provisioning.
install -D -m 0644 "$check/geoclue-radio.service" /run/systemd/system/marble-radio-hal.service
install -D -m 0644 "$check/geoclue-worker.conf" "/run/systemd/system/$geo_worker.d/90-hvf.conf"
install -D -m 0644 "$check/geoclue-user.conf" "/run/systemd/user/$geo_user.d/95-hvf-exit.conf"
mkdir -p /run/systemd/system/ofono.service.d
printf '[Unit]\nConditionPathExists=/run/marble-hvf-real-radio-present\n' \
    > /run/systemd/system/ofono.service.d/90-hvf-no-radio.conf
systemctl daemon-reload
as_user systemctl --user daemon-reload
v8_geo_idle

v8_geo_call &
first_call=$!
v8_geo_call
wait "$first_call"
v8_geo_owner
first_start=$(systemctl show -p ExecMainStartTimestampMonotonic --value "$geo_worker")
test "$first_start" -gt 0
v8_geo_wait_idle 40 1
echo 'marble_v8_geoclue_cycle=pass|request=1|concurrent-calls=2|exit=idle-30s|failed=0,0'

v8_geo_call
v8_geo_owner
second_start=$(systemctl show -p ExecMainStartTimestampMonotonic --value "$geo_worker")
test "$second_start" -gt "$first_start"
v8_geo_wait_idle 40 2
echo 'marble_v8_geoclue_cycle=pass|request=2|exit=idle-30s|failed=0,0'

v8_geo_call
v8_geo_owner
as_user systemctl --user stop "$geo_user"
v8_geo_wait_idle 10 3
echo 'marble_v8_geoclue_user_stop=pass|provider=stopped|failed=0,0'

v8_geo_call
v8_geo_owner
as_user systemctl --user stop "$geo_user"
v8_geo_wait_idle 10 4
echo 'marble_v8_geoclue_repeated_demand=pass|activations=4|failed=0,0'
