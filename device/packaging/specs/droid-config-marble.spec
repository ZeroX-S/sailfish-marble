Name: droid-config-marble
Version: 1.0
Release: 8.marble1
Summary: Sailfish device configuration for the Xiaomi Redmi Note 12 Turbo
License: LicenseRef-Marble-Device-Configuration
AutoReqProv: no
Requires: systemd
Requires: dconf
Requires: mce
Requires: dsme
Requires: connman
Requires: sailjail
Requires: usb-moded
Requires(pre): shadow-utils
Requires(post): shadow-utils

%description
Sailfish device configuration for the Xiaomi Redmi Note 12 Turbo for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%pre
if ! getent group nfc >/dev/null; then
    /usr/sbin/groupadd -r nfc || exit 1
fi
if ! getent passwd nfc >/dev/null; then
    /usr/sbin/useradd -r -g nfc -M -d /var/lib/nfcd -s /sbin/nologin nfc || exit 1
fi
if ! getent group system >/dev/null; then
    /usr/sbin/groupadd -g 1000 system || exit 1
fi
if ! getent passwd system >/dev/null; then
    /usr/sbin/useradd -r -u 1000 -g system -M -d / -s /sbin/nologin system || exit 1
fi
test "$(id -u system)" = 1000 && test "$(id -g system)" = 1000 || exit 1
if ! getent passwd radio >/dev/null; then
    /usr/sbin/useradd -r -U -M -d /var/empty -s /sbin/nologin radio || exit 1
fi
if getent group sailfish-radio >/dev/null; then
    /usr/sbin/usermod -a -G sailfish-radio radio || exit 1
fi
if ! getent passwd defaultuser >/dev/null && ! getent group defaultuser >/dev/null; then
    /usr/sbin/groupadd -g 100000 defaultuser || exit 1
fi

%post
if ! getent group defaultuser >/dev/null; then
    /usr/sbin/groupadd -g 100000 defaultuser || exit 1
fi
if ! getent passwd defaultuser >/dev/null; then
    /usr/sbin/useradd -u 100000 -g defaultuser -M -d /home/defaultuser -s /bin/sh defaultuser || exit 1
fi
test "$(id -u defaultuser)" = 100000 && test "$(id -g defaultuser)" = 100000 || exit 1
while read -r operation user group; do
    [ "$operation" = m ] || continue
    getent group "$group" >/dev/null || continue
    /usr/sbin/usermod -a -G "$group" "$user" || exit 1
done < /usr/share/marble-config/defaultuser-groups.conf
/usr/bin/dconf update

%files -f %{marble_stage}/files/%{name}
