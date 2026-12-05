#!/bin/sh
# The only dialing endpoint in this guest is qemu-radio-mock.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
finish() {
    rc=$?
    if [ "$rc" -ne 0 ]; then
        for file in /run/fixture.log /run/ofono.log /run/dbus.log; do
            [ ! -f "$file" ] || tail -140 "$file"
        done
    fi
    printf 'volte_mock_rc=%s\n' "$rc"
    /qemu-poweroff
}
trap finish 0

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /run
test ! -e /dev/wwan_ioctl
printf 'volte_kernel=%s\n' "$(uname -r)"

mkdir /run/binderfs /run/dbus
mount -t binder -o max=3 binder /run/binderfs
libexec=/usr/libexec/marble-modem
/usr/libexec/marble-hal/hal-helper binder-create /run/binderfs
for name in binder hwbinder; do
    chmod 0666 "/run/binderfs/$name"
    test -e "/dev/$name" || : > "/dev/$name"
    mount --bind "/run/binderfs/$name" "/dev/$name"
done
cp "$libexec/gbinder.conf" /etc/gbinder.conf
printf '%s\n' 'android.hardware.radio@1.5::IRadio/slot1' > /run/hidl
printf '%s\n' 'vendor.qti.hardware.radio.ims.IImsRadio/imsradio0' > /run/aidl
"$libexec/hwservicemanager" /dev/hwbinder /run/hidl &
"$libexec/servicemanager" /dev/binder /run/aidl &
/qemu-radio-mock > /run/fixture.log 2>&1 &
mock=$!
attempt=0
until grep -Fq 'fixture radio services ready' /run/fixture.log; do
    kill -0 "$mock"
    [ "$attempt" -lt 15 ]
    attempt=$((attempt + 1))
    sleep 1
done

dbus-uuidgen > /etc/machine-id
dbus-daemon --system --nofork > /run/dbus.log 2>&1 &
dbus_pid=$!
attempt=0
while [ ! -S /run/dbus/system_bus_socket ]; do
    kill -0 "$dbus_pid"
    [ "$attempt" -lt 10 ]
    attempt=$((attempt + 1))
    sleep 1
done

"$libexec/prepare-radio-account"
mkdir -p /var/lib/ofono
chown 1001:1001 /var/lib/ofono
cp /volte-fixture.conf /etc/ofono/binder.conf
grep -Fxq 'extPlugin=qti' /etc/ofono/binder.d/99-marble-volte-v1.conf
: > /run/fixture-fail-allow
LD_BIND_NOW=1 ofonod -n -d '*' -p qti,binder > /run/ofono.log 2>&1 &
ofono_pid=$!

call() {
    busctl --system call org.ofono "$@"
}
call_until() {
    attempt=0
    until call "$@"; do
        kill -0 "$ofono_pid"
        [ "$attempt" -lt 15 ]
        attempt=$((attempt + 1))
        sleep 1
    done
}
properties_until() {
    want=$1
    shift
    attempt=0
    while [ "$attempt" -lt 18 ]; do
        result=$(call "$@" 2>/dev/null) || result=
        if printf '%s\n' "$result" | grep -Eq "$want"; then
            printf '%s\n' "$result"
            return 0
        fi
        kill -0 "$ofono_pid"
        attempt=$((attempt + 1))
        sleep 1
    done
    printf 'wanted %s, last properties %s\n' "$want" "$result" >&2
    return 1
}

modem=/ril_0
ims=org.ofono.IpMultimediaSystem
cm=org.ofono.ConnectionManager
voice=org.ofono.VoiceCallManager
properties_until "$modem" / org.ofono.Manager GetModems
call_until "$modem" org.ofono.Modem SetProperty sv Powered b true
call_until "$modem" org.ofono.Modem SetProperty sv Online b true
properties_until '"Registered" b true' "$modem" "$ims" GetProperties
properties_until '"VoiceCapable" b true' "$modem" "$ims" GetProperties
properties_until '"Attached" b false' "$modem" "$cm" GetProperties
grep -F 'fixture getDataRegistrationState_1_5:' /run/fixture.log
printf 'volte_mock_attach_initial=false\n'

dbus-monitor --system "type='signal',interface='$voice'" > /run/call-signals.log &
monitor=$!
sleep 1
call "$modem" "$voice" Dial ss 10000 default
properties_until 'voicecall01' "$modem" "$voice" GetCalls
call "$modem/voicecall01" org.ofono.VoiceCall Hangup
properties_until '^a\(oa\{sv\}\) 0$' "$modem" "$voice" GetCalls
grep -F 'member=CallAdded' /run/call-signals.log
grep -F 'member=CallRemoved' /run/call-signals.log
printf 'volte_mock_outgoing=passed\n'

: > /run/fixture-incoming
properties_until 'voicecall01' "$modem" "$voice" GetCalls
call "$modem/voicecall01" org.ofono.VoiceCall Answer
properties_until '"State" s "active"' "$modem" "$voice" GetCalls
call "$modem/voicecall01" org.ofono.VoiceCall Hangup
properties_until '^a\(oa\{sv\}\) 0$' "$modem" "$voice" GetCalls
printf 'volte_mock_incoming=passed\n'
kill "$monitor"

call "$modem" "$ims" SetProperty sv Registration s disabled
properties_until '"Registered" b false' "$modem" "$ims" GetProperties
call "$modem" "$ims" SetProperty sv Registration s enabled
call "$modem" "$ims" Register
properties_until '"Registered" b true' "$modem" "$ims" GetProperties
printf 'volte_mock_registration_toggle=passed\n'

grep -F 'fixture IMS dial 10000' /run/fixture.log
grep -F 'fixture IMS answer' /run/fixture.log
grep -F 'fixture IMS hangup' /run/fixture.log
grep -F 'Merging /etc/ofono/binder.d/99-marble-volte-v1.conf' /run/ofono.log
grep -F 'qti: connected to vendor.qti.hardware.radio.ims.IImsRadio/imsradio0' /run/ofono.log
for plugin in binderplugin.so binder-ext-qti.so; do
    awk -v file="/usr/lib64/ofono/plugins/$plugin" '$NF == file {print; exit}' \
        "/proc/$ofono_pid/maps" | grep -F "$plugin"
done

fixture_until() {
    attempt=0
    until grep -E "$1" /run/fixture.log; do
        kill -0 "$mock"
        [ "$attempt" -lt 18 ]
        attempt=$((attempt + 1))
        sleep 1
    done
}
properties_until '"SubscriberIdentity" s "001010000000001"' "$modem" org.ofono.SimManager GetProperties
call / org.nemomobile.ofono.ModemManager SetDefaultDataSim s 001010000000001
fixture_until 'fixture setDataAllowed: allowed=1 error=[1-9]'
properties_until '"Attached" b false' "$modem" "$cm" GetProperties
echo 'volte_mock_registered_allow_error=detached'

: > /run/fixture-deny-registration
: > /run/fixture-network-change
rm /run/fixture-fail-allow
fixture_until 'fixture setDataAllowed: allowed=1 error=0'
fixture_until 'fixture getDataRegistrationState_1_5: serial=[0-9]+ state=3'
properties_until '"Attached" b false' "$modem" "$cm" GetProperties
echo 'volte_mock_denied_allow_ok=detached'

rm /run/fixture-deny-registration
: > /run/fixture-network-change
properties_until '"Attached" b true' "$modem" "$cm" GetProperties
echo 'volte_mock_registered_allow_ok=attached'
