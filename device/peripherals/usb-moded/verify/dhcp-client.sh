#!/bin/sh
set -eu
case "$1" in
    bound|renew)
        [ "$ip" = 192.168.231.2 ]
        [ "$subnet" = 255.255.255.252 ]
        [ -z "${router:-}" ]
        ip address replace "$ip/30" dev "$interface"
        echo "DHCP address=$ip subnet=$subnet router=${router:-absent}"
        ;;
esac
