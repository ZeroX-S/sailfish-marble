Name: adaptation-marble-iris-firmware-path
Version: 0.1
Release: 1
Summary: Locate the board's existing Qualcomm Iris firmware on official LVM
License: MIT
BuildArch: noarch
Requires: adaptation-marble-halium-official-std = 0.1-19
%global __os_install_post %{nil}
%global debug_package %{nil}
%description
Resolve the kernel's qcom/vpu/vpu20_4v.mbn request to the checked on-device
vendor image. No firmware is redistributed, no module is reloaded and no
codec is selected for Android or Sailfish.
%install
mkdir -p %{buildroot}/lib/firmware/qcom/vpu
ln -s /var/lib/marble-halium/partitions/vendor/firmware/vpu20_4v.mbn %{buildroot}/lib/firmware/qcom/vpu/vpu20_4v.mbn
%pre
set -eu
printf '%%s  %%s\n' 62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365 /var/lib/marble-halium/partitions/vendor/firmware/vpu20_4v.mbn | sha256sum -c -
%files
%defattr(-,root,root,-)
%dir /lib/firmware/qcom/vpu
/lib/firmware/qcom/vpu/vpu20_4v.mbn
