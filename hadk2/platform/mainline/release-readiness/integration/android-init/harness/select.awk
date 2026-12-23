# No implicit opt-in. A single explicit 0 or 1 is accepted.
{
    for (i=1; i<=NF; ++i) {
        if ($i == "--") { ended=1; continue }
        if ($i !~ /^marble[.]hardware_policy(=|$)/) continue
        if (ended || seen++ || $i !~ /^marble[.]hardware_policy=[01]$/) bad=1
        if ($i == "marble.hardware_policy=1") selected=1
    }
}
END {
    if (bad || NR!=1 || NF==0) exit 41
    print selected ? "candidate" : "original"
}
