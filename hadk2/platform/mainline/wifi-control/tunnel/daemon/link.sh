# No production executable is started or replaced.
compile src/dns-systemd-resolved.c dns-control.o
compile src/inet.c inet-fixed.o
compile plugins/vpn.c vpn-fixed.o
compile route-view.c view.o
gcc -pie -Wl,-z,now,-z,relro -o route-view view.o
compile mask-tests.c tests.o
gcc -pie -Wl,-z,now,-z,relro -o mask-tests tests.o
./mask-tests
abi(){
 readelf --wide --dyn-syms "$1" |awk '$5=="GLOBAL"&&$7!="UND"&&$8~/^(connman_|g_dbus_)/{print $8}'|sort -u
}
deps(){
 readelf -d "$1" |awk '/NEEDED/ {print $NF}' |sort -u
}
abi /usr/sbin/connmand >stock.exports
deps /usr/sbin/connmand >stock.libs
[ "$(wc -l <stock.exports)" -gt 200 ]
common=
for obj in all/*.o;do
 case "$obj" in all/src_dns-systemd-resolved.o|all/src_inet.o|all/plugins_vpn.o)continue;;esac
 common="$common $obj"
done
[ "$(ls all/*.o|wc -l)" = 108 ]
link_connmand_candidate(){
 sleep 1
 out=$1
 shift
 gcc -pie -Wl,-z,now,-z,relro,--as-needed,--export-dynamic,--version-script=src/connman.ver,-rpath-link,/usr/lib64:/lib64:/lib  \
    -o "$out" $common "$@" -l:libdbus-1.so.3 -l:libglib-2.0.so.0 -l:libgobject-2.0.so.0 -l:libgio-2.0.so.0  \
    -l:libdbusaccess.so.1 -l:libdbuslogserver-dbus.so.1 -l:libglibutil.so.1 -l:libgofono.so.2 -l:libgofonoext.so.1  \
    -l:libgsupplicant.so.1 -l:libip4tc.so.2 -l:libiphb.so.0 -l:libmce-glib.so.1 -l:libnl-3.so.200 -l:libnl-genl-3.so.200  \
    -l:libsystemd.so.0 -l:libxtables.so.12 -l:libresolv.so.2 -lm -ldl -lrt
 n=$(nm "$out"|grep -c ' __connman_builtin_[a-z_]*$')
 [ "$n" = 19 ]
 strip --strip-unneeded "$out"
 readelf -h "$out" |grep -q 'Machine:.*AArch64'
 readelf -d "$out" |grep -q BIND_NOW
 if readelf -d "$out" |grep -E 'RUNPATH|RPATH';then exit 43;fi
 abi "$out" >new.exports
 deps "$out" >new.libs
 echo "target=$out|plugins=$n|exports=$(wc -l <new.exports)|old_exports=$(wc -l <stock.exports)|libs=$(wc -l <new.libs)|old_libs=$(wc -l <stock.libs)"
 if ! cmp -s stock.exports new.exports;then diff -u stock.exports new.exports|head -20;exit 44;fi
 if ! cmp -s stock.libs new.libs;then diff -u stock.libs new.libs|head -20;exit 45;fi
 echo "abi=$out|public_names=equal|needed=equal|rpath=none|bind_now=yes"
}
link_connmand_candidate route-only dns-control.o all/src_inet.o all/plugins_vpn.o
link_connmand_candidate dns-fixed all/src_dns-systemd-resolved.o all/src_inet.o all/plugins_vpn.o
link_connmand_candidate dual-fixed all/src_dns-systemd-resolved.o inet-fixed.o vpn-fixed.o
