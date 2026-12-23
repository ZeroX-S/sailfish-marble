Name: adaptation-marble-pinyin-compat
Version: 0.1
Release: 4
Summary: Simplified stroke and TT9 Pinyin support for the Marble Chinese layouts
License: MIT AND LGPL-3.0-only
BuildArch: noarch
Requires: jolla-keyboard = 0.11.13-1.33.1.jolla
Requires: jolla-keyboard-keypad = 0.11.13-1.33.1.jolla
Requires: jolla-keyboard-layout-chinese = 0.11.13-1.33.1.jolla
Requires: tt9-dictionary-zh-cn = 1.4-1.5.1.jolla
%global __os_install_post %{nil}
%global debug_package %{nil}
%description
Route five-key and wildcard strokes to a local simplified character table.
Keep both Pinyin layouts on the stock TT9 dictionary and clear composition on focus transfer.
This package leaves the official keyboard files and enabled layouts unchanged.
The installed keyboard package has a transaction trigger for this directory.

%install
k=%{buildroot}/usr/share/maliit/plugins/com/jolla
l=%{buildroot}/usr/share/licenses/%{name}
mkdir -p "$k/handlers" "$k/layouts" "$l"
install -m644 %{_sourcedir}/handlers/* "$k/handlers/"
install -m644 %{_sourcedir}/layouts/marble_zh_cn_pinyin.conf "$k/layouts/"
install -m644 %{_sourcedir}/license/* "$l/"
ln -s MarblePinyinInputHandler.qml "$k/handlers/Xt9CpInputHandler.qml"
ln -s zh_cn_pinyin.qml "$k/layouts/marble_zh_cn_pinyin.qml"
%files
%defattr(-,root,root,-)
/usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinInputHandler.qml
/usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinPredictor.qml
/usr/share/maliit/plugins/com/jolla/handlers/MarbleStroke.js
/usr/share/maliit/plugins/com/jolla/handlers/MarbleStrokeData.js
/usr/share/maliit/plugins/com/jolla/handlers/Xt9CpInputHandler.qml
/usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.conf
/usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.qml
%license /usr/share/licenses/%{name}
