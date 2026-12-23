%global debug_package %{nil}
%global __os_install_post %{nil}
Name: adaptation-marble-init-policy
Version: 0.1
Release: 1.hadk2.9
Summary: Verified private Marble hardware service policy, opt-in at boot
License: GPL-2.0-only
ExclusiveArch: aarch64
Requires: kernel-uname-r(7.2.8-marble-hadk2)
Requires: adaptation-marble-halium-official-std = 0.1-19.hadk2.2
Requires: adaptation-marble-startup-readiness = 0.1-2.hadk2.2
Requires: adaptation-marble-halium-sensors = 0.1-56.hadk2.2
Requires: lxc = 6.0.6+git2-1.8.4.jolla
Requires: /bin/sh
AutoReqProv: no
%description
The original launcher remains selected on normal boots. Only the explicitly
selected Marble trial passes an independently verified, prepared configuration
to the hardware container. No donor files, test init or hardware probes.
%install
base=%{buildroot}/usr/share/marble-init-policy
mkdir -p "$base"
cp -R %{_sourcedir}/policy/. "$base/"
find "$base" -type d -exec chmod 755 {} +
find "$base" -type f -exec chmod 644 {} +
dest=%{buildroot}/usr/libexec/marble-policy-launch
install -Dm755 %{_sourcedir}/launch/select.sh "$dest/select.sh"
for item in prepare.sh selected.sh select.awk launcher.sha256;do
 install -m644 "%{_sourcedir}/launch/$item" "$dest/$item"
done
install -Dm644 %{_sourcedir}/zzz-marble-hardware-policy.conf %{buildroot}/usr/lib/systemd/system/droid-hal-init.service.d/zzz-marble-hardware-policy.conf
%files
%defattr(-,root,root,-)
/usr/share/marble-init-policy
/usr/libexec/marble-policy-launch
/usr/lib/systemd/system/droid-hal-init.service.d/zzz-marble-hardware-policy.conf
