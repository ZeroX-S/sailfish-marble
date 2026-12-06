#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-p10-camera-capture
root=root/fixture-android
for mode in managed unmanaged allocation-failure fence-failure; do
    rm -f "$root/frame.nv12" "$root/frame.ppm"
    set -- env LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap
    case $mode in
        unmanaged) set -- "$@" FIXTURE_UNMANAGED=1 ;;
        allocation-failure) set -- "$@" FIXTURE_ALLOC_FAIL=1 ;;
        fence-failure) set -- "$@" FIXTURE_BAD_FENCE=1 ;;
    esac
    rc=0
    "$@" chroot "$root" /system/bin/bootstrap/linker64 /probe > "$mode.log" 2>&1 || rc=$?
    case $mode in
        allocation-failure|fence-failure)
            test "$rc" -ne 0
            test ! -e "$root/frame.nv12"
            if [ "$mode" = allocation-failure ]; then
                grep -q 'stage=preallocate' "$mode.log"
                if grep -q 'step=armed' "$mode.log"; then exit 1; fi
            else grep -q 'stage=release-fence' "$mode.log"; fi ;;
        *)
            test "$rc" -eq 0
            (cd "$root" && sha256sum -c <<'SUMS'
a9a4cf5fbf092978bccee73c883308dc50a12caa607a48d1d86d2056629759ab  frame.nv12
5955bbad4096c6e72c8881241007d3dad5953375b1f2a43a31adf861a719da9b  frame.ppm
SUMS
            )
            grep -q 'step=closed' "$mode.log" ;;
    esac
    printf 'probe_fixture=%s|passed\n' "$mode"
done
