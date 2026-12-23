# No hardware opens. Match the current GPU against both nodes prepared for it.
# Each admitted device has an independently pinned, complete LXC profile.
kgsl_profile(){
    gpu=/sys/class/kgsl/kgsl-3d0
    [ "$(readlink -f "$gpu/device")" = /sys/devices/platform/soc@0/3d00000.gpu ] ||return 1
    number=$(cat "$gpu/dev") ||return 1
    case "$number" in 502:0|503:0) ;;*)return 1;;esac
    for dev in /dev/kgsl-3d0 /run/marble-hwc2-prepare/dev/kgsl-3d0;do
        [ -c "$dev" ] && [ ! -L "$dev" ] ||return 1
        code=$(stat -Lc %t:%T "$dev") ||return 1
        [ "$(printf '%d:%d' "0x${code%:*}" "0x${code#*:}")" = "$number" ] ||return 1
    done
    printf '%s\n' "${number%:*}"
}
major=$(kgsl_profile) ||fail kgsl-node
printf '%s\n' "$major" > "$view/run/kgsl.major"
board_list=$pkg/board.$major.sha256
