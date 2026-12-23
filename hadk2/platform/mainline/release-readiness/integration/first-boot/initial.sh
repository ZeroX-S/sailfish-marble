#!/bin/sh
# Provide first-boot defaults in the temporary candidate only.
set -eu
[ -f /etc/marble-trial9 ] && [ ! -L /etc/marble-trial9 ]
[ -d /etc ] && [ ! -L /etc ] && [ ! -L /etc/hostname ]
if [ ! -e /etc/hostname ];then
 # Private, unregistered trial. A model name is sufficient. No serial number.
 (umask 022;set -C;echo marble > /etc/hostname)
fi
[ -s /etc/hostname ] && [ -f /etc/hostname ] && [ ! -L /etc/hostname ]
