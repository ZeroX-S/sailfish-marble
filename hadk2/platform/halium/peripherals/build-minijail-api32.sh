#!/bin/bash
# Build the Android 12.1 VNDK libminijail with the policy EOF fix.
set -euo pipefail

if (( $# != 6 )); then
    printf 'Usage: %s ANDROID_CLANG NDK_SYSROOT MINIJAIL_GIT LIBCAP_INCLUDE LIBCAP_SO OUTPUT_DIR\n' "$0" >&2
    exit 2
fi

clang=$(command -v -- "$1")
sysroot=$(realpath -- "$2")
source_repo=$(realpath -- "$3")
cap_include=$(realpath -- "$4")
libcap=$(realpath -- "$5")
output=$(realpath -m -- "$6")
script_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
revision=e7d503239f6038425139b9106427144ec007e5ae

mkdir -p -- "$output"
source_dir=$(mktemp -d "$output/source.XXXXXXXX")
trap 'rm -r -- "$source_dir"' EXIT
git -C "$source_repo" archive "$revision" | tar -xf - -C "$source_dir"
patch --directory "$source_dir" -p1 < "$script_dir/minijail-api32-check-policy-eof.patch"

common=(--target=aarch64-linux-android32 "--sysroot=$sysroot"
    -D_FILE_OFFSET_BITS=64 -DALLOW_DEBUG_LOGGING -DALLOW_DUPLICATE_SYSCALLS
    '-DDEFAULT_PIVOT_ROOT="/var/empty"' '-DPRELOADPATH="/system/lib64/libminijailpreload.so"'
    -I"$cap_include" -I"$source_dir")

for kind in syscalls constants; do
    "$clang" "${common[@]}" -dD -E "$source_dir/gen_$kind.c" > "$source_dir/$kind.i"
    sh "$source_dir/gen_$kind.sh" "$source_dir/$kind.i" "$source_dir/lib$kind.gen.c"
done

"$clang" "${common[@]}" -std=gnu11 -O2 -Wall -Wno-single-bit-bitfield-constant-conversion \
    -fPIC -mno-outline-atomics \
    -fstack-protector-strong -shared -nostdlib -fuse-ld=lld \
    -Wl,-soname,libminijail.so,--no-undefined,--build-id=sha1,-z,relro,-z,now \
    "$source_dir/"{bpf,libminijail,signal_handler,syscall_filter,syscall_wrapper,system,util,libconstants.gen,libsyscalls.gen}.c \
    -o "$source_dir/libminijail.so" "$libcap" -lc -ldl -lm
install -m 0644 "$source_dir/libminijail.so" "$output/libminijail.so"
printf 'minijail_api32=ready|aosp=%s\n' "$revision"
