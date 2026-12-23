%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
Name: adaptation-marble-mce-display
Version: 1.122.7
Release: 2
Summary: Wait for the Marble 0b panel before fading up the backlight
License: LGPL-2.1-only
ExclusiveArch: aarch64
Requires: mce = 1.122.7-1.43.1.jolla
Requires: adaptation-marble-sensorfw-als = 0.15.3-4
Requires(pre): mce = 1.122.7-1.43.1.jolla
Requires(pre): adaptation-marble-sensorfw-als = 0.15.3-4
AutoReqProv: no

%description
Avoid the legacy level-one write while the DSI host has not been powered
for this panel. Use the usual compositor acknowledgement and fade. The
private service mount leaves all distribution-owned files unmodified.

%install
install -Dm755 %{_sourcedir}/display.so %{buildroot}/usr/lib64/marble-als/display.so
install -Dm644 %{_sourcedir}/98-marble-display.conf %{buildroot}/usr/lib/systemd/system/mce.service.d/98-marble-display.conf

%pre
set -eu
echo '75952acfab7ee45073b491775511756a33e68efb854f7c6dd87eecf867200f96  /usr/lib64/mce/modules/display.so
a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  /usr/libexec/marble-als/mce
ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b  /usr/lib/systemd/system/mce.service.d/99-marble-light.conf'|sha256sum -c -
for p in /usr/lib64/marble-als /usr/lib/systemd/system/mce.service.d;do
 [ -d "$p" ] && [ ! -L "$p" ] && [ "$(stat -c '%%u:%%g:%%a' "$p")" = 0:0:755 ] ||exit 32
done

%files
%defattr(-,root,root,-)
/usr/lib64/marble-als/display.so
/usr/lib/systemd/system/mce.service.d/98-marble-display.conf
