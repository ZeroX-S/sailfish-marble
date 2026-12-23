# Use the actual read-only source and only create symlinks and empty file
# entries in a detached 16 MiB tmpfs. Nothing mounts on a live Android path.
(
    set -o pipefail
    tmp=$target
    isolated=$4
    case "$isolated" in /run/mbl-input10.????????/lab);;*)exit 42;;esac
    [ ! -e "$isolated/$name" ] && [ ! -L "$isolated/$name" ]
    mkdir -m700 "$isolated/$name"
    sandbox=$isolated/$name
    mkdir -m700 "$sandbox/source"
    mount --bind "$target" "$sandbox/source"
    mount -o remount,bind,ro,nodev,nosuid,noexec "$sandbox/source"
    [ "$(stat -c %d:%i "$target")" = "$(stat -c %d:%i "$sandbox/source")" ]
    cp "$isolated/replica" "$sandbox/helper"
    chmod 700 "$sandbox/helper"
    echo "BINARY_PIN  $sandbox/helper"|"$bb" sha256sum -s -c -
    guard(){
     env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
      /usr/sbin/capsh --drop=DROP_NAMES --no-new-privs --shell=/bin/sh -- -c \
      'exec /usr/sbin/chroot "$1" /helper "$2" "$3"' metadata "$sandbox" "$1" "$name"
    }
    guard copy
    measure(){
      ( cd "$sandbox/replica"
        [ "$(stat -c %d .)" != "$(stat -c %d "$target")" ]
        manifest |"$bb" sha256sum |cut -d' ' -f1
      )
    }
    raw=$(cd "$target";manifest|"$bb" sha256sum|cut -d' ' -f1)
    before=$(measure)
    [ "$raw" = "$before" ] ||exit 57
    guard adjust
    after=$(measure)
    case "$name" in
      vendor) expected=764ea2b56ed24ede2290ec4f3fb6c482bc8fc5bc5d1e9f91e27af56b4f60d3fa;;
      system) expected=92672979052fcc354e57e4f0111892620801fe236c639e3f3b51fa71d56753c4;;
      odm) expected=784b2a970e455760ba1c1da99c6cc31ae02381fa8fb6ac54c3e1a1137dfd3465;;
    esac
    echo "adjusted=$name|from=$raw|to=$after"
    [ "$after" = "$expected" ] ||exit 58
    guard undo
    [ "$(measure)" = "$before" ] && [ "$(cd "$target";manifest|"$bb" sha256sum|cut -d' ' -f1)" = "$raw" ] ||exit 59
    echo "reverted=$name|identical=1|source_changed=0|bytes_copied=0"
    umount "$sandbox/source"
)
