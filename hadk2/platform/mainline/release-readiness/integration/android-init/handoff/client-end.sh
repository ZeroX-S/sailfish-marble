[ "$count" = 2 ]
echo "lookup_end=$(cut -d' ' -f1 /proc/uptime)"
[ "$(grep -cF 'Unable to set property "ctl.interface_start"' lab/hsm)" = 1 ]
echo 'requests_before_response=1'
