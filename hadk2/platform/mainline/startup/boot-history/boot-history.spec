Name: adaptation-marble-boot-history
Version: 0.1
Release: 1
Summary: Store bounded Marble startup results and GPU readiness information
License: GPL-2.0-only
BuildArch: noarch
Requires: adaptation-marble-boot-feedback = 0.1-3
Requires: adaptation-marble-halium-official-std >= 0.1-19
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Save only the published boot result, service outcomes and selected GPU
timing counters. Keep eight root-only boot summaries. A path unit watches
for publication and a one-shot timer catches early missed publications.
%install
install -Dm755 %{_sourcedir}/collect.sh %{buildroot}/usr/libexec/marble-boot-history/collect.sh
for ext in path timer service; do
 install -Dm644 %{_sourcedir}/marble-boot-history.$ext %{buildroot}/usr/lib/systemd/system/marble-boot-history.$ext
done
for ext in path timer;do
 mkdir -p %{buildroot}/usr/lib/systemd/system/${ext}s.target.wants
 ln -s ../marble-boot-history.$ext %{buildroot}/usr/lib/systemd/system/${ext}s.target.wants/marble-boot-history.$ext
done
%post
systemctl daemon-reload || :
%preun
if [ "$1" -eq 0 ];then
 systemctl stop marble-boot-history.timer marble-boot-history.path marble-boot-history.service || :
fi
%postun
systemctl daemon-reload || :
%files
%defattr(-,root,root,-)
/usr/libexec/marble-boot-history
/usr/lib/systemd/system/marble-boot-history.*
/usr/lib/systemd/system/paths.target.wants/marble-boot-history.path
/usr/lib/systemd/system/timers.target.wants/marble-boot-history.timer
