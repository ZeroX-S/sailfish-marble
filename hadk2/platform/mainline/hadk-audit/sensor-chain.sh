set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
cat /etc/sensorfw/primaryuse.conf
ls -l /etc/sensorfw/sensord.conf.d/
for f in /etc/sensorfw/sensord.conf.d/*.conf;do if [ -f "$f" ];then echo "$f";grep -Ei 'als|light|[Pp]rox|orientation|hybris|android' "$f" |head -15;fi;done
for p in /usr/libexec/marble*/*sensor*;do if [ -f "$p" ]; then echo "$p";fi;done
systemctl show -p ExecStart -p MainPID marble-halium-sensor-hal.service marble-halium-sensor-registry.service
for u in marble-halium-sensor-registry.service marble-halium-sensor-hal.service sensorfwd.service;do
 journalctl -b -u "$u" -o cat --no-pager |grep -iE 'illumin|tcs370|light[_ ]sensor|ambient|lux|(^|[^a-z])als([^a-z]|$)|prox|adaptor .*failed|sensor.*hal.*ready'|tail -18|cut -b1-186
done
for f in /run/marble-halium-sensor-registry/root/registry/sensors/config/*370* /run/marble-halium-sensor-registry/root/registry/sensors/config/*light*;do
 if [ -f "$f" ];then echo "reg=${f##*/}";fi
done
grep 'libhybris.*adaptor' /proc/$(pidof sensorfwd)/maps |awk '{print $6}' |sort -u
for n in 1 2 3;do
 printf 'lux=';busctl --system --auto-start=no --timeout=3 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux || :
 sleep .25
done
ls /run/marble-halium-sensor-*/ |head -30
