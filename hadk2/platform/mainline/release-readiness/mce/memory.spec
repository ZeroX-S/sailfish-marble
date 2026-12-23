Name: adaptation-marble-mce-memory
Version: 0.1
Release: 2
Summary: Memory pressure fallback for Marble with cgroup v2 and PSI
License: LGPL-2.1-only
Requires: mce = 1.122.7-1.43.1.jolla
Requires: adaptation-marble-halium-official-std = 0.1-19
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Use a final MCE module after all original modules. It remains inactive when
a standard provider publishes a memory level. PSI is sampled alongside
MemAvailable. Activation is deferred to the next natural MCE startup.
%install
install -Dm755 %{_sourcedir}/marble-mempsi.so %{buildroot}/usr/lib64/mce/modules/marble-mempsi.so
install -Dm644 %{_sourcedir}/93-marble-memory.ini %{buildroot}/etc/mce/93-marble-memory.ini
%pre
set -eu
echo '383be4de11a221bfbca76b6735c85dd4595c8aa02500f2d9879863dcdf8201ae  /etc/mce/10mce.ini'|sha256sum -c -
echo '0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /usr/libexec/marble-official/mce/mce'|sha256sum -c -
for f in /etc/mce/*.ini;do
 case "$f" in */10mce.ini|*/93-marble-memory.ini) continue;;esac
 if grep -q '^[[:space:]]*Modules[[:space:]]*=' "$f";then exit 1;fi
done
%files
%defattr(-,root,root,-)
/usr/lib64/mce/modules/marble-mempsi.so
/etc/mce/93-marble-memory.ini
