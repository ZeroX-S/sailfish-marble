%global debug_package %{nil}
%global __os_install_post %{nil}
Name: adaptation-marble-ims-events
Version: 0.1
Release: 1
Summary: Respond to rmnet IPv6 changes without polling every second
License: GPL-2.0-only
ExclusiveArch: aarch64
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: iproute = 6.9.0+git2-1.8.4.jolla
Requires: busybox = 1.36.1+git11-1.15.3.jolla
Requires: /bin/sh
AutoReqProv: no

%description
Preserve the stock IMS routing and cleanup operations. Replace only the
periodic reconciliation trigger with rtnetlink events, a timeout and a
fallback to the original policy if the event listener is lost.

%install
install -Dm755 %{_sourcedir}/ims-events.sh %{buildroot}/usr/libexec/marble-idle/ims-ipv6-events
install -Dm644 %{_sourcedir}/80-marble-events.conf %{buildroot}/usr/lib/systemd/system/marble-ims-ipv6-policy.service.d/80-marble-events.conf

%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-idle
/usr/libexec/marble-idle/ims-ipv6-events
%dir /usr/lib/systemd/system/marble-ims-ipv6-policy.service.d
/usr/lib/systemd/system/marble-ims-ipv6-policy.service.d/80-marble-events.conf
