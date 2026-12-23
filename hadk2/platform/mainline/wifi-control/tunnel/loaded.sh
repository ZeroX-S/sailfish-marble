#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|loaded=$(wc -l </proc/modules)"
awk '$1 ~ /^(veth|dummy|nf_|ip[6]?t_|ip[6]?_tables|nfnetlink|libcurve|libchacha|libpoly|nft_|bridge|stp|llc|wireguard|udp_tunnel|ip6_udp|tun$|x_tables|xt_|af_key|sch_|cls_)/ {print "loaded="$1"|refs="$3"|holders="$4"|state="$5}' /proc/modules |sort
stat -c '%n %Y' /sys/module/*/uevent |awk '$2>=1797756450 {print}'|head -16
echo "taint=$(cat /proc/sys/kernel/tainted)|end=$(cat /proc/sys/kernel/random/boot_id)"
