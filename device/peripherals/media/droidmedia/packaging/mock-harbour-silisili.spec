Name: worker9a-mock-harbour-silisili
Version: 1
Release: 1
Summary: QEMU-only Harbour Silisili dependency fixture
License: MIT
BuildArch: noarch
Requires: droidmedia
Requires: gstreamer1.0-droid

%description
Exercises the same two RPM dependency names as Harbour Silisili.

%install
install -d %{buildroot}%{_datadir}/worker9a-mock-harbour-silisili
echo "Marble QEMU dependency fixture" > %{buildroot}%{_datadir}/worker9a-mock-harbour-silisili/README

%files
%{_datadir}/worker9a-mock-harbour-silisili
