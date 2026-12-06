Name: droid-hal-marble-kernel-modules
Version: 1.0
Release: 1.marble1
Summary: Matched Marble GKI kernel modules and load configuration
License: GPL-2.0-only
AutoReqProv: no
Requires: kmod

%description
Matched Marble GKI kernel modules and load configuration for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%post
/sbin/depmod -a 5.10.245-gki-g992742f9cdcc

%postun
if [ -d /lib/modules/5.10.245-gki-g992742f9cdcc ]; then
    /sbin/depmod -a 5.10.245-gki-g992742f9cdcc
fi

%files -f %{marble_stage}/files/%{name}
