"""Trace calls to the two ring handlers and their allocation leaf, no packet data.
The 7.2.8 kernel here lacks funcgraph-retval, so bracket by the calling timer.
"""
import subprocess
from pathlib import Path

def render():
    base=Path(__file__).with_name('reaped.sh').read_text()
    start=base[:base.index('  for opt in funcgraph-abstime')]
    start+=r'''  echo 0 >"$inst/events/timer/timer_expire_exit/enable" ||ret=22
'''
    start+=base[base.index('  echo nop'):base.index('f=ath11k_dp_rx_process_mon_rings')]
    start+=r'''names='ath11k_dp_service_mon_ring ath11k_dp_rx_process_mon_rings ath11k_dp_rx_process_mon_status ath11k_dp_rx_alloc_mon_status_buf ath11k_dp_rx_mon_status_bufs_replenish ath11k_hal_rx_buf_addr_info_get'
echo "$names" > "$inst/set_ftrace_filter"
[ "$(wc -l < "$inst/set_ftrace_filter")" = 6 ]
for f in $names;do
 grep -Fxq "$f [ath11k]" "$inst/set_ftrace_filter"
done
echo function > "$inst/current_tracer"
echo 1 > "$inst/events/timer/timer_expire_exit/enable"
: >"$inst/trace"
'''
    start+=base[base.index('capture(){'):base.index('echo "boot=$b|run=')]
    start=start.replace('echo 128 >','echo 384 >').replace('sleep 8','sleep 12')
    start=start.replace('One narrow function-graph view of the count of status buffers serviced.',
                        'Only report six named driver callbacks and the enclosing timer boundary.')
    start+=r'''echo "boot=$b|run=${w##*/}|abi=ath11k-ring-count"
echo "$first"
echo "$last"
taskset -c 0 nice -n 19 awk -v names="$names" '
BEGIN{ split(names,k," ");for(j=1;j<=6;j++)indexof[k[j]]=j }
!/^#/ && match($0,/\[[0-9][0-9][0-9]\] /) {
 cpu=substr($0,RSTART+1,3)+0
 if(!match($0,/[0-9]+[.][0-9]+: /))next
 row=substr($0,RSTART);split(row,a," ");sub(/:$/,"",a[1])
 if(a[2] in indexof){
   event=indexof[a[2]]
   if(event==1){if(active[cpu])overlap++;active[cpu]=1;starts++}
   if(active[cpu])print a[1],cpu,event
   else if(event!=6)outside++
 }else if(a[2]=="timer_expire_exit:"&&active[cpu]){
   print a[1],cpu,0
   active[cpu]=0
   stops++
 }
}
END{print "starts="starts+0"|ends="stops+0"|overlap="overlap+0"|outside="outside+0;exit(starts<200||overlap||stops!=starts)}' "$inst/trace"
'''
    start+=base[base.index("awk -F: '/^(overrun"):]
    subprocess.run(['sh','-n'],input=start,check=True,text=True)
    return start
if __name__=='__main__':print(render(),end='')
