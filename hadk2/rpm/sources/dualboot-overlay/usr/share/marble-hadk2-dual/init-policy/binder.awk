# Preserve all bytes of the observed preamble. The stock launcher appends
# exactly two cgroup rules and one bind per Binder node, in this order.
BEGIN { node[1]="binder"; node[2]="hwbinder"; node[3]="vndbinder" }
!tail { print; if ($0=="lxc.mount.entry = /proc/sys/vm/mmap_rnd_compat_bits proc/sys/vm/mmap_rnd_compat_bits none bind 0 0") tail=1; next }
{
    n=int((tail-1)/3)+1
    field=(tail-1)%3
    if (tail>9) exit 1
    if (field==2) {
        if ($0!="lxc.mount.entry = /dev/" node[n] " dev/" node[n] " none bind,create=file 0 0") exit 2
        print
    } else {
        prefix=field==0 ? "lxc.cgroup.devices.allow = c " : "lxc.cgroup2.devices.allow = c "
        if (NF!=5 || $4!~/^[1-9][0-9]*:[0-9]+$/ || $0!=prefix $4 " rwm") exit 3
        if (field==0) {
            if (seen[$4]++ || (getline observed < "/run/binder.nodes") != 1 || observed != node[n] " " $4) exit 4
            val=$4
            split(val,v,":")
            if (v[1]+0>4095 || v[2]+0>1048575 || (n>1 && major!=v[1])) exit 5
            major=v[1]
        } else if (val!=$4) exit 6
        print prefix node[n] " rwm"
    }
    tail++
}
END { if (tail!=10 || (getline observed < "/run/binder.nodes") != 0) exit 7 }
