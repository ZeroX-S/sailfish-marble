# The Qualcomm provider checks a fixed power_supply/battery path before
# registration. Use a link in the Android tmpfs /dev. Keep enumeration intact.
provider=vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
source_hash=796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08
result_hash=51581aff72a238e9daee47d03c98910c92b16ba5e10f7fbc18fcafe581a15175
target=/dev/marble-health-qcom-battmgr-capacity
original=/sys/class/power_supply/battery/capacity
mount_line="lxc.mount.entry = /run/marble-halium/hardware-policy/health-capacity.so $provider none bind,ro,nosuid,nodev 0 0"
check_source(){
    (
        cd "$source" ||exit 1
        for p in vendor/lib64 vendor/lib64/hw vendor/etc/vintf vendor/etc/vintf/manifest odm odm/etc odm/etc/vintf;do
            directory "$p" ||exit 1
        done
        for file in "$provider" vendor/etc/vintf/manifest_ukee.xml odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml;do
            plain "$file" ||exit 1
        done
        [ "$(stat -c %u:%g:%a:%s "$provider")" = 0:0:644:88192 ] ||exit 1
        "$bb" sha256sum -s -c - <<PINS
$source_hash  $provider
d0a78aa9cc0d093ef76dbbcc2892e24ce265b0778f809f20bcc6388d86d8de24  vendor/etc/vintf/manifest_ukee.xml
771347ed8eeeca22ed98f490be200b4fb4fa37ad79a3ee0e7cba5e1ad0ee297d  odm/etc/vintf/manifest_marble.xml
d79a8058bf0dd9d4cf7bf65f6ef2f47c3fd9452e641ebc746465d619aabb509c  vendor/etc/vintf/manifest/android.hardware.health@2.1.xml
PINS
    )
}
check_args(){
    # Verify input from the actual system or the private launch fixture.
    plain "$1" ||return 1
    awk '
      {for(i=1;i<=NF;i++){
           if($i=="--" || $i ~ /^androidboot[.]init_rc(=|$)/)bad=1
           if($i ~ /^marble[.]hardware_policy(=|$)/ && ($i!="marble.hardware_policy=1" || ++m!=1))bad=1
           if($i ~ /^androidboot[.]product[.]hardware[.]sku(=|$)/ && ($i!="androidboot.product.hardware.sku=marble" || ++h!=1))bad=1
           if($i ~ /^androidboot[.]product[.]vendor[.]sku(=|$)/ && ($i!="androidboot.product.vendor.sku=ukee" || ++v!=1))bad=1
       }}
      END{exit bad || NR!=1 || h!=1 || v!=1 || m!=1}' "$1"
}
capacity_file(){
    plain "$1" && [ "$(stat -c %u:%g:%a:%s:%h "$1")" = 0:0:644:88192:1 ] &&
    echo "$result_hash  $1" | "$bb" sha256sum -s -c -
}
make_capacity(){
    # One 40-byte, NUL-delimited literal in .rodata [23920,27577).
    # No instructions, relocations or other paths are changed. Never
    # open the source for writing, and reject any other donor version.
    from=$source/$provider
    destination=$1/health-capacity.so
    empty "$destination" && [ "${#target}" = 40 ] ||return 1
    [ "$("$bb" dd if="$from" bs=1 skip=26595 count=40 2>/dev/null)" = "$original" ] ||return 1
    (
       set -C
       { "$bb" head -c 26595 "$from" && printf '%s' "$target" && "$bb" tail -c +26636 "$from"; } > "$destination"
    ) ||return 1
    chmod 644 "$destination" ||return 1
    capacity_file "$destination" ||return 1
    printf '%s\n' "$mount_line" >>"$1/android.conf"
}
