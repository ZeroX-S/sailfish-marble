Name:           droid-config-halium-marble
Version:        0.1
Release:        5
Summary:        Sailfish OS Halium test configuration for Xiaomi marble
License:        GPL-2.0-only
Source0:        %{name}-%{version}.tar.gz
BuildArch:      noarch
Requires:       droid-config-halium
Requires:       lxc
Requires:       systemd
Requires:       util-linux
Requires:       busybox-symlinks-coreutils
Requires:       busybox-symlinks-grep
Requires:       gawk
Requires:       libgbinder
Requires:       qt5-plugin-generic-evdev

%description
Device configuration for a first Sailfish OS Halium LXC boot on Xiaomi
marble with an externally staged Android 12.1 Halium system/vendor pair.

%prep
%setup -q

%install
install -D -m 0755 sparse/usr/bin/droid/marble-halium-mount.sh %{buildroot}/usr/bin/droid/marble-halium-mount.sh
install -D -m 0755 sparse/usr/bin/droid/marble-halium-start.sh %{buildroot}/usr/bin/droid/marble-halium-start.sh
install -D -m 0644 sparse/usr/share/marble-halium/android.conf %{buildroot}/usr/share/marble-halium/android.conf
install -D -m 0644 sparse/etc/gbinder.d/90-marble.conf %{buildroot}/etc/gbinder.d/90-marble.conf
for unit in mount-android droid-hal-init post-droid-hal-init wait_for_keymaster; do
    path=/usr/lib/systemd/system/${unit}.service.d/90-marble.conf
    install -D -m 0644 "sparse${path}" "%{buildroot}${path}"
done

%files
%defattr(-,root,root,-)
/usr/bin/droid/marble-halium-mount.sh
/usr/bin/droid/marble-halium-start.sh
%dir /usr/share/marble-halium
/usr/share/marble-halium/android.conf
%dir /etc/gbinder.d
%config(noreplace) /etc/gbinder.d/90-marble.conf
%dir /usr/lib/systemd/system/mount-android.service.d
/usr/lib/systemd/system/mount-android.service.d/90-marble.conf
%dir /usr/lib/systemd/system/droid-hal-init.service.d
/usr/lib/systemd/system/droid-hal-init.service.d/90-marble.conf
%dir /usr/lib/systemd/system/post-droid-hal-init.service.d
/usr/lib/systemd/system/post-droid-hal-init.service.d/90-marble.conf
%dir /usr/lib/systemd/system/wait_for_keymaster.service.d
/usr/lib/systemd/system/wait_for_keymaster.service.d/90-marble.conf
