# No hwmon node changes. Temporarily hide the private symlink during a
# scheduled IPHB sample. The real attributes stay mounted read-only.
[ "$i" = 24 ] && [ -L "$cpu" ] && [ "$(readlink "$cpu")" = /run/controlled ] ||exit 61
[ ! -e /run/paused ]
mv "$cpu" /run/paused
echo "private_cpu_hidden=$(clock)|raw_mC=$(cat /run/controlled/temp)"
[ ! -e "$cpu" ]
n=0
while [ "$n" -lt 6 ];do
 sleep 3.9
 feed
 n=$((n+1))
 sample "hidden$n"
 if [ "$core" = '(-9999,)' ];then break;fi
done
mv /run/paused "$cpu"
echo "private_cpu_restored=$(clock)|raw_mC=$(cat "$cpu/temp")"
[ -L "$cpu" ] && [ "$core" = '(-9999,)' ] || exit 62
n=0
while [ "$n" -lt 5 ];do
 sleep 3.9
 feed
 n=$((n+1))
 sample "restored$n"
 if [ "$core" != '(-9999,)' ];then break;fi
done
[ "$core" != '(-9999,)' ] ||exit 63
if [ "$mode" = repair ];then
 [ "$battery" != '(-9999,)' ] ||exit 64
else
 [ "$battery" = '(-9999,)' ] ||exit 65
fi
echo "lifecycle=complete|clock_alarm=unavailable|no_real_suspend=1"
