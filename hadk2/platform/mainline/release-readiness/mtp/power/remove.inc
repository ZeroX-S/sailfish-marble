db -U --oldpackage --test v1.rpm
db -U --oldpackage v1.rpm
present 1
echo 'downgrade=identical|scripts=0|unit_not_activated=1'
erase
rpm -qa --qf "$qf" |sort|cmp - system_before
[ ! -e "$unit" ] && [ ! -e "$exe" ] && [ ! -L "$unit" ] && [ ! -L "$exe" ]
echo 'production_rpm_inventory=same|production_dropin=absent'
