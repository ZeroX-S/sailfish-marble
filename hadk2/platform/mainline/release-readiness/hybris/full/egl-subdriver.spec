Name: adaptation-marble-egl-subdriver
Version: 0.1
Release: 1
Summary: Resolve the existing Marble Adreno EGL helper from the libhybris default path
License: MIT
BuildArch: noarch
Requires: libhybris >= 0.0.5.58-1.14.1.bso
Requires: libhybris-libEGL >= 0.0.5.58-1.14.1.bso
AutoReqProv: no
%global debug_package %{nil}
%global _build_id_links none
%description
Expose only eglSubDriverAndroid.so in the existing droid-hybris path.
No embedded vendor binaries or changes to the standard loader path.
%install
dir=%{buildroot}/usr/libexec/droid-hybris/system/lib64
mkdir -p "$dir"
ln -s /vendor/lib64/egl/eglSubDriverAndroid.so "$dir/eglSubDriverAndroid.so"

%pre
set -eu
d=/usr/libexec/droid-hybris
v=/vendor/lib64/egl/eglSubDriverAndroid.so
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
[ -f "$v" ] && [ ! -L "$v" ] ||exit 1
echo "0c96bd8ca3f2302dc0187cb10408ead359c1fa6f72128d4207f026e092ac1b31  $v" |sha256sum -c -
for p in "$d" "$d/system" "$d/system/lib64";do
 [ ! -L "$p" ] ||exit 2
 if [ -e "$p" ];then
  [ -d "$p" ] && [ "$(stat -c %%u:%%g:%%a "$p")" = 0:0:755 ] ||exit 3
 fi
done
link=$d/system/lib64/eglSubDriverAndroid.so
if [ -e "$link" ] || [ -L "$link" ];then
 [ "$1" -gt 1 ] && [ "$(readlink "$link")" = "$v" ] && [ "$(rpm -qf --qf '%%{NAME}' "$link")" = "%{name}" ] ||exit 4
fi

%files
%defattr(-,root,root,-)
%attr(0755,root,root) %dir /usr/libexec/droid-hybris
%attr(0755,root,root) %dir /usr/libexec/droid-hybris/system
%attr(0755,root,root) %dir /usr/libexec/droid-hybris/system/lib64
/usr/libexec/droid-hybris/system/lib64/eglSubDriverAndroid.so
