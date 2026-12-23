# Scope is the existing scratch directory only. Never load this pair in the running DSME service.
[ "$PWD" = "$work" ] && [ "$mode" = repair ] && [ ! -e package ] ||exit 58
rpm -K --nosignature staged.rpm
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' staged.rpm)" = 'adaptation-marble-dsme-temperature-0.1-1.hadk2.8.aarch64|5040bcc38bedcb43051a0578e2409c936abe5562' ]
[ "$(rpm -qpl staged.rpm |wc -l)" = 3 ]
[ "$(rpm -qp --requires staged.rpm |grep -Fxc 'kernel-uname-r(7.2.8-marble-hadk2)')" = 1 ]
mkdir package
rpm2cpio staged.rpm > current.cpio
(cd package; "$bb" cpio -idu < ../current.cpio
sha256sum -c - <<'PAIRS'
ef8336dc3d0bffe5d5bfbd775ae61f2a4ad3c480493380da7d80c28158faa9ac  etc/dsme/modules.conf
711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f  usr/lib64/dsme/marble-iphb.so
7c383b5c841016c065de7a3e45784153f68f7905ebd15e4ef277e74a39049919  usr/lib64/dsme/marble-thermal.so
PAIRS
)
cmp observer.so package/usr/lib64/dsme/marble-thermal.so
echo "pair=hadk2.8|module_payload_only=1|kernel_changed=0|installed=0"
