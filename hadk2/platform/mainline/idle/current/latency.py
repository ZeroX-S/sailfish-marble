"""Reuse the private timer trace and export only selected timestamps and CPU indices."""
import subprocess
from pathlib import Path

def generate():
    buf=Path(__file__).with_name('timers.sh').read_text()
    buf=buf.replace("ev='timer/hrtimer_expire_entry timer/timer_expire_entry'",
        """ev='timer/timer_expire_entry timer/timer_start power/cpu_idle irq/irq_handler_entry'
node=/sys/class/net/wlan0
[ "$(cat "$node/device/vendor"):$(cat "$node/device/device")" = 0x17cb:0x1103 ]
[ "$(basename "$(readlink -f "$node/device/driver")")" = ath11k_pci ]
[ "$(cat "$node/carrier")" = 1 ] && [ "$(cat "$node/operstate")" = up ]
echo "bus=17cb:1103|driver=ath11k_pci|up=1|carrier=1"
for f in rx_packets tx_packets rx_dropped rx_errors tx_errors;do echo "net_before=$f|$(cat "$node/statistics/$f")";done
""")
    buf=buf.replace('echo 384 >','echo boot > "$inst/trace_clock"\necho 1344 >')
    buf=buf.replace('sleep 14','sleep 9')
    begin=buf.index("taskset -c 0 nice -n 19 awk '")
    end=buf.index("awk -F:",begin)
    buf=buf[:begin]+r'''taskset -c 0 nice -n 19 awk '
/^#/ { next }
{
  if (!match($0,/\[[0-9][0-9][0-9]\] /)) next
  cpu=substr($0,RSTART+1,3)+0
  if (!match($0,/[0-9]+[.][0-9]+: [a-z0-9_]+:/))next
  row=substr($0,RSTART);n=split(row,a," ")
  sub(/:$/,"",a[1])
  if (a[2]=="cpu_idle:") {
      id=-1; state=-2
      for(i=3;i<=n;i++){split(a[i],b,"=");if(b[1]=="cpu_id")id=b[2];else if (b[1]=="state")state=b[2]}
      if(id!=cpu||state!~/^(0|1|-1|4294967295)$/)bad++
      print a[1],cpu,(state==0?"i0":state==1?"i1":"out");idle++
  } else if(a[2]=="irq_handler_entry:") {
      label="other"
      for (i=3;i<=n;i++){
        if(a[i]=="name=arch_timer")label="local"
        if(a[i]=="name=arch_mem_timer")label="broadcast"
        if(a[i]=="name=apps_rsc")label="rsc"
      }
      print a[1],cpu,label;irq++
  } else if(a[2]=="timer_expire_entry:"||a[2]=="timer_start:"){
      for(i=3;i<=n;i++)if(a[i]=="function=ath11k_dp_service_mon_ring"){
        if(a[2]=="timer_expire_entry:"){print a[1],cpu,"ring";count++}
        else { print a[1],cpu,"rearm";armed++ }
      }
  }
}
END{print "enter_exit="idle"|irqs="irq"|ring="count"|rearm="armed"|bad="bad+0;exit(!idle||!irq||bad||!count||!armed)}' "$inst/trace"
for f in rx_packets tx_packets rx_dropped rx_errors tx_errors;do echo "net_after=$f|$(cat "$node/statistics/$f")";done
[ "$(cat "$node/carrier")" = 1 ] && [ "$(cat "$node/operstate")" = up ]
'''+buf[end:]
    subprocess.run(['sh','-n'],input=buf,text=True,check=True)
    return buf
if __name__=='__main__':print(generate(),end='')
