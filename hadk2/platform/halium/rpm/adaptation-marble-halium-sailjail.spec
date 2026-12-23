Name:           adaptation-marble-halium-sailjail
Version:        0.1
Release:        1
Summary:        Stock application sandbox startup for the Marble Halium sidecar
License:        GPL-2.0-only
Source0:        %{name}-%{version}.tar.gz
BuildArch:      noarch
Requires:       sailjail
Requires:       firejail
Requires:       systemd

%description
Set up the packaged Sailjail and Firejail entry points during startup of the
Marble sidecar and start the Sailfish application permission daemon.

%prep
%setup -q

%install
install -D -m 0755 prepare-sidecar-sailjail.sh %{buildroot}/usr/libexec/marble-halium-sailjail/prepare.sh
units=%{buildroot}/usr/lib/systemd/system
install -D -m 0644 marble-halium-sailjail.service "$units/marble-halium-sailjail.service"
mkdir -p "$units/marble-halium-development.target.wants"
ln -s ../marble-halium-sailjail.service "$units/marble-halium-development.target.wants/marble-halium-sailjail.service"

%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-halium-sailjail
/usr/libexec/marble-halium-sailjail/prepare.sh
/usr/lib/systemd/system/marble-halium-sailjail.service
/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-sailjail.service
