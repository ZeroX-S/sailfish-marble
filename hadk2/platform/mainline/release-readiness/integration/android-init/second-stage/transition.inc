# Preserve the v9 rollback profile, then upgrade just the policy.
db -U --test next/policy.rpm
db -U next/policy.rpm
capture next
cool upgraded
db -V $(cat verify.names) > "$w/check-next"
[ ! -s "$w/check-next" ]
(cd "$root";"$bb" sha256sum -s -c "$pkg/next-control.sha256")
echo 'verified=50|files=83|modules=1393|hardware_policy=10'
/bin/sh "$pkg/next-stage.sh" "$root"
capture next
db -U --test --oldpackage change/adaptation-marble-init-policy.rpm
db -U --oldpackage change/adaptation-marble-init-policy.rpm
capture trial
db -V $(cat verify.names) > "$w/check-previous"
[ ! -s "$w/check-previous" ]
(cd "$root";"$bb" sha256sum -s -c "$pkg/control.sha256")
echo 'downgrade=10-to-9|verified=50|files=83|real_rpm=untouched'
