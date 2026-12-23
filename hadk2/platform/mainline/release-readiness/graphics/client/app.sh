#!/bin/sh
# No live bus, home, desktop, user input or audio stack. Only a
# synthetic keyboard connected via a private server to a disposable process.
set -eu
cd /run
[ "$$" = 1 ] && [ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ]
[ ! -e /run/display ] && [ ! -e /dev/input ] && [ ! -e /dev/snd ] && [ ! -e /dev/block ]
[ ! -e /run/dbus ] && [ ! -e /run/user ] && [ ! -e /run/pulse ]
[ -z "$(ls -A /run/test)" ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(ls -A /dev|sort|tr '\n' ' ')" = 'dma_heap kgsl-3d0 null random shm urandom zero ' ]
[ "$(ls -A /dev/dma_heap)" = system ]
sha256sum -c - <<'PINS'
631dc0b2af6b1c5617fa7de158d0c283eaa8066343eae62ab6e23705d62bb28e  /usr/bin/jolla-calculator
89c688509d182aefa80c521fcff0caefdb89f8bb078281fb3ad672cfed643103  /usr/share/jolla-calculator/calculator.qml
40816815c781f19fc8b2dd0868865c074b11dc2a106c7d2374a5e5a9dceebc0c  /usr/share/jolla-calculator/pages/CalculatorPage.qml
9392b8b30f71ea09aa3bb23cf331cf4a9ae7fc67d484658d4f4713a65918132f  /usr/lib64/qt5/qml/Sailfish/Calculator/libsailfishcalculatorplugin.so
PINS
prefix=/usr/libexec/marble-turnip
(cd "$prefix";/usr/libexec/marble-official/busybox sha256sum -s -c SHA256SUMS)
echo "app_identity=stock-calculator|usr=ro|home=empty|renderer=private|bus=separate"
cat > /run/private.conf <<'BUS'
<busconfig><type>session</type><listen>unix:path=/run/private/bus</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="*"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
chmod 644 /run/private.conf
export HOME=/run/private XDG_RUNTIME_DIR=/run/private
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/private/bus DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/no-system-bus
export XDG_DATA_HOME=/run/private/data XDG_CONFIG_HOME=/run/private/config XDG_CACHE_HOME=/run/private/cache
export DCONF_PROFILE=/etc/isolated-profile QT_PLUGIN_PATH=/usr/lib64/qt5/plugins
export QT_QPA_PLATFORM=wayland QSG_RENDER_LOOP=basic QT_IM_MODULE=compose
export PULSE_SERVER=unix:/run/absent-pulse
export LANG=C LC_ALL=C
capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec dbus-daemon --config-file=/run/private.conf --fork --nopidfile'
[ -S /run/private/bus ]
echo "e6e2bc42b27d89851077393796c458bfc2439f5c10fcc63554ba9a3b600385f1  /usr/libexec/dconf-service" |sha256sum -c -
capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec /usr/libexec/dconf-service' > /run/dconf.log 2>&1 &
prefs=$!
sleep .35
kill -0 "$prefs"
[ "$(readlink "/proc/$prefs/exe")" = /usr/libexec/dconf-service ] ||exit 52
capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c '
    set -eu
    name=$(gdbus call --session --timeout 2 -d org.freedesktop.DBus -o /org/freedesktop/DBus -m org.freedesktop.DBus.NameHasOwner ca.desrt.dconf)
    [ "$name" = "(true,)" ]
    echo "isolated_preferences=ready|ui_ratio=$(dconf read /desktop/sailfish/silica/theme_pixel_ratio)"'
export CASE_ID=$1
capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c '
    set -eu
    [ "$(id -u)" = 100000 ] && [ "$(id -g)" = 100000 ]
    grep -Eq "^CapEff:[[:space:]]+0+$" /proc/self/status
    . /usr/libexec/marble-turnip/wayland-client.env
    exec /run/calc-server "$CASE_ID"
'

[ ! -s /run/dconf.log ] || { head -c 600 /run/dconf.log;exit 53; }
echo "settings_scope=temporary|prefs_errors=0"
