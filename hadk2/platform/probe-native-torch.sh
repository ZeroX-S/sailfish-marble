#!/bin/sh
set -eu

leds=/sys/class/leds
switch="$leds/led:switch_0/brightness"
left="$leds/led:torch_0/brightness"
right="$leds/led:torch_3/brightness"

for path in "$switch" "$left" "$right"; do
    case "$(readlink -f "$path")" in
        *:qcom,pm8350c@2:qcom,flash_led@ee00/leds/*/brightness) ;;
        *) exit 1 ;;
    esac
    test "$(cat "$path")" = 0
done

if [ "$#" = 0 ]; then
    printf '%s\n' 'marble_native_torch=ready|mode=idle|controller=pm8350c|channels=0,3'
    exit 0
fi
if [ "$#" != 1 ] || [ "$1" != --run ]; then exit 2; fi

cleanup()
{
    printf '0\n' > "$switch"
    printf '0\n' > "$left"
    printf '0\n' > "$right"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
printf '25\n' > "$left"
printf '25\n' > "$right"
printf '1\n' > "$switch"
sleep 0.12
test "$(cat "$switch")" -gt 0
cleanup
trap - EXIT

test "$(cat "$switch")" = 0
test "$(cat "$left")" = 0
test "$(cat "$right")" = 0
printf '%s\n' 'marble_native_torch=ready|mode=bounded-pulse|channels=0,3|requested_ma_each=25|requested_ms=120|cleanup=off'
