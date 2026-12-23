set -eu
for r in /bin/sh /usr/bin/sha256sum 'libc.so.6(GLIBC_2.34)(64bit)' 'libsystemd.so.0()(64bit)';do
 rpm -q --whatprovides "$r" ||:
done
rpm -q --qf '%{NEVRA}\n' adaptation-marble-halium-gnss
for k in /usr/libexec/marble-supervise /usr/lib/systemd/system/marble*-*.service.d/85-marble-watch.conf;do [ ! -e "$k" ] && [ ! -L "$k" ];done
echo "unused=1"
command -v sha256sum
echo "hz=$(getconf CLK_TCK)"
