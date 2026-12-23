#!/bin/bash
set -euo pipefail
exec /opt/sailfish-hadk/platform/sdks/sfossdk/sdk-chroot -u builder -m all /bin/bash -ec '
cd /home/builder
sb2 -t SailfishOS-5.1.0.11-aarch64 /bin/bash -ec "for p in dbus-1 glib-2.0 gobject-2.0 gio-2.0 libudev libkmod ssu-sysinfo dsme sailfishaccesscontrol libsystemd;do echo \$p;pkg-config --modversion \$p || :;done; which autoreconf libtoolize automake autoconf || :"
'
