# Parse the kernel's mount table. Do not infer storage from a directory name.
BEGIN {
    if (target!="/" && target!="/sysroot") exit 10
    home=(target=="/"?"":target) "/home"
}
{
    if (NF<10 || $3!~/^[0-9]+:[0-9]+$/) bad=1
    if ($5==home || index($5,home "/")==1) bad=1
    if ($5=="/run") {
        runs++
        if ($(NF-2)!="tmpfs" || $4!="/" || $6!~/^rw(,|$)/) bad=1
    }
    if ($5==target) {
        roots++
        if ($(NF-2)!="overlay" || $(NF-1)!="overlay" || $4!="/" || $6!~/^rw(,|$)/) bad=1
        n=split($NF,opts,",")
        for (i=1;i<=n;i++) {
            if (opts[i]~/^lowerdir=/ && (++lo!=1 || opts[i]!="lowerdir=/run/marble-trial/source/marble-trial9")) bad=1
            if (opts[i]~/^upperdir=/ && (++up!=1 || opts[i]!="upperdir=/run/marble-trial/memory/upper")) bad=1
            if (opts[i]~/^workdir=/ && (++wk!=1 || opts[i]!="workdir=/run/marble-trial/memory/work")) bad=1
            if (opts[i]~/^lowerdir[+]=/ || opts[i]~/^datadir/) bad=1
        }
    }
}
END {exit (bad || roots!=1 || runs!=1 || lo!=1 || up!=1 || wk!=1)}
