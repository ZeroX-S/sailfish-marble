# Use this exact version of the on-device boot profile plus the policy
# selector, inside the test view only. Do not emit raw arguments.
mkdir "$view/proc"
echo "8b3d08fa3f43235b8c5ffbd7adbe5e7b89dd73f4d617ce184b8f98ce0b41ee01  /proc/cmdline"|sha256sum -c -
arg=$view/proc/cmdline
printf '%s marble.hardware_policy=1\n' "$(cat /proc/cmdline)" >"$arg"
echo "1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed  $arg"|sha256sum -c -
mv "$arg" saved-args
for val in \
 'androidboot.product.hardware.sku=marble marble.hardware_policy=1' \
 'androidboot.product.vendor.sku=ukee marble.hardware_policy=1' \
 'androidboot.product.hardware.sku=marble androidboot.product.vendor.sku=ukee' \
 'androidboot.product.hardware.sku=marblein androidboot.product.vendor.sku=ukee marble.hardware_policy=1' \
 'androidboot.product.hardware.sku=marble androidboot.product.vendor.sku=taro marble.hardware_policy=1' \
 'androidboot.product.hardware.sku=marble androidboot.product.vendor.sku=ukee -- marble.hardware_policy=1';do
 echo "$val" >"$arg";reject --view-stage sku
done
for val in androidboot.product.hardware.sku=marble androidboot.product.vendor.sku=ukee marble.hardware_policy=1 androidboot.init_rc=other;do
 printf '%s %s\n' "$(cat saved-args)" "$val" >"$arg";reject --view-stage sku
done
cp saved-args "$arg"
provider=vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
health_hash=796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08
result_hash=51581aff72a238e9daee47d03c98910c92b16ba5e10f7fbc18fcafe581a15175
for f in "$provider" vendor/etc/vintf/manifest_ukee.xml odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml;do
 [ ! -L "$src/$f" ] && [ -f "$src/$f" ]
 mkdir -p "$copy/${f%/*}"
 cp -p "$src/$f" "$copy/$f"
 [ "$(stat -Lc %d "$copy/$f")" != "$(stat -Lc %d "$src/$f")" ]
done
for f in "$provider" vendor/etc/vintf/manifest_ukee.xml odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml;do
 printf 'x' >>"$copy/$f"
 reject --view-stage health-input
 cp -p "$src/$f" "$copy/$f"
done
chmod 755 "$copy/$provider"
reject --view-stage health-input
chmod 644 "$copy/$provider"
[ ! -e "$out" ] && [ ! -L "$out" ]
echo "profile_cases=15|cmdline=fit|vendor=verified"
