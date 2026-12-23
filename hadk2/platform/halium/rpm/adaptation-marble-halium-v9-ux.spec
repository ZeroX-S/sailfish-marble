Name: adaptation-marble-halium-v9-ux
Version: 0.1
Release: 1
Summary: Marble Sailfish V9 display, keyboard, HTTP and input defaults
License: MIT
BuildArch: noarch
Source0: %{name}-%{version}.tar.gz
Requires: dconf
Requires: jolla-keyboard-layout-chinese = 0.11.13-1.33.1.jolla
Requires: jolla-keyboard-keypad = 0.11.13-1.33.1.jolla
Requires: tt9-dictionary-zh-cn = 1.4-1.5.1.jolla
Requires: sailfish-content-graphics-default-z2.0 = 1.4.8-1.12.1.jolla
Requires: sailfish-content-graphics-closed-z2.0 = 0.7.2-1.5.1.jolla

%description
Board-owned configuration drop-ins and a separate TT9-backed Pinyin layout
for the Marble Sailfish 5.3.0.26 Halium adaptation.

%prep
%setup -q

%build

%install
mkdir -p %{buildroot}
cp -a etc usr var %{buildroot}/

%files
%defattr(-,root,root,-)
%config(noreplace) /etc/dconf/db/vendor.d/90-marble-screen
%config(noreplace) /etc/dconf/db/vendor.d/zz-marble-pinyin
%config(noreplace) /etc/mce/90-marble.ini
%config(noreplace) /etc/profile.d/90-marble-soup.sh
/usr/lib/environment.d/90-marble-soup.conf
/usr/lib/systemd/user.conf.d/90-marble-soup.conf
/usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinInputHandler.qml
/usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinPredictor.qml
/usr/share/maliit/plugins/com/jolla/handlers/Xt9CpInputHandler.qml
/usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.conf
/usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.qml
/var/lib/environment/nemo/90-marble-soup.conf
