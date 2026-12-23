# Normalize only the two device rules directly preceding the SDSP bind.
BEGIN {
    if (sdsp !~ /^10:[0-9]+$/) exit 1
    legacy = "lxc.cgroup.devices.allow = c "
    unified = "lxc.cgroup2.devices.allow = c "
    mount = "lxc.mount.entry = /run/marble-halium-sensors/dev/sdsp dev/sdsprpc-smd none bind,create=file 0 0"
}
$0 == mount {
    if (++count != 1 || prior != legacy sdsp " rw" || current != unified sdsp " rw")
        exit 1
    prior = legacy "10:261 rw"
    current = unified "10:261 rw"
}
NR > 2 { print prior }
{ prior = current; current = $0 }
END {
    if (count != 1) exit 1
    print prior
    print current
}
