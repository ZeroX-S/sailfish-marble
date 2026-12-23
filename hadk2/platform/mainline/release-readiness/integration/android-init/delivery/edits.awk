# The second file contains only one-based line ranges and new policy text.
# The hash of both files is verified before the first read.
NR == FNR { line[FNR]=$0; last=FNR; next }
$1 == "copy" && NF == 3 && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ {
    lo = int($2); hi = int($3)
    if (lo<1 || hi>last || hi<lo) exit 31
    for (i=lo;i<=hi;i++) print line[i]
    next
}
substr($0,1,4) == "add:" { print substr($0,5); next }
{ exit 32 }
