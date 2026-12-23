#!/bin/bash
# Compile the affected objects without deploying or loading a module.
set -euo pipefail
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
cd "$1"
out=$PWD/new-abi
build=(make -s -C linux O="$out" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS)
cp "$out/.config" "$out/config.accepted"
"${build[@]}" -j4 modules_prepare
cmp "$out/config.accepted" "$out/.config"
targets=(net/ipv4/ah4.o net/ipv6/ah6.o net/ipv4/netfilter/{iptable_nat,iptable_raw,iptable_security,ipt_REJECT,ipt_rpfilter}.o
    net/ipv6/netfilter/{ip6table_raw,ip6t_REJECT}.o net/netfilter/{nf_nat_core,nf_log_syslog,xt_owner}.o
    net/l2tp/{l2tp_core,l2tp_ip,l2tp_ip6}.o drivers/net/ppp/{ppp_generic,pppoe,ppp_async,ppp_synctty,ppp_mppe,bsd_comp,ppp_deflate}.o
    fs/quota/netlink.o fs/nls/nls_utf8.o fs/overlayfs/super.o)
"${build[@]}" -j4 "${targets[@]}"
cd "$out"
for f in "${targets[@]}";do
 llvm-readelf -h "$f"|grep -q 'Machine:.*AArch64'
 sha256sum "$f"
done
echo "compiled_count=${#targets[@]}|scope=objects-only|phone_changes=0"
