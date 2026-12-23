# Test eager symbol resolution in this private view, before opening the bus.
# --version exits before any MCE plugin initialization. Never call the live daemon.
[ "$$" = 1 ] && [ ! -e /run/dbus/system_bus_socket ] && [ ! -e /dev/snd ] ||exit 62
[ ! -e /sys/power ] && [ ! -e /dev/input/event2 ] ||exit 63
[ -z "$(ls -A /sys)" ]
echo '87f225f6ca05179e05f0829525a76c7e07b50a734b7ed7c53b46cf91b863e00b  /run/expected-modules'|sha256sum -c -
for exe in /usr/libexec/marble-official/mce/mce /usr/libexec/marble-als/mce;do
 count=0
 for name in $(sed -n 's/^Modules=//p' /run/expected-modules |tr ';' ' ');do
  module=/usr/lib64/mce/modules/$name.so
  [ -f "$module" ]
  export exe module
  capsh --drop=all --no-new-privs --shell=/bin/sh -- -c '
   grep -Eq "^CapEff:[[:space:]]+0+$" /proc/self/status ||exit 64
   exec env LD_BIND_NOW=1 /lib/ld-linux-aarch64.so.1 --preload "$module" "$exe" --version
  ' >/run/version 2>/run/errors || { cat /run/errors;exit 65; }
  [ ! -s /run/errors ] || { cat /run/errors;exit 66; }
  grep -Eq '^[^ ]+ v1.122.7$' /run/version || { head -3 /run/version;exit 67; }
  echo "resolved=$name|image=$exe"
  count=$((count+1))
  sleep 0.12
 done
 [ "$count" = 24 ] ||exit 68
 echo "link_load=$exe|count=$count|initialize_modules=0"
done
