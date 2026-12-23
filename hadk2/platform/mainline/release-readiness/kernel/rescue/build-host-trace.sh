#!/bin/bash
# Test-only USB host module. Never ship or load on the handset.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH
export LOCALVERSION=-marble-hadk2 KBUILD_BUILD_VERSION=8-postmarketOS
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
src=$PWD/linux
out=$PWD/power-abi/obj
[ "$(cat "$out/include/config/kernel.release")" = 7.2.8-marble-hadk2 ]
sha256sum --quiet -c - <<'SUM'
387b7b0f9341f323cbf321002ebfff21182891aeebbd7561cbafdc906b591a6c  linux/drivers/net/usb/usbnet.c
727ab055fc12f3668b6991fe065376f4539ed6c4768a9a04505c290b1b46db19  power-abi/obj/Module.symvers
SUM
flavour=${2:-events}
case "$flavour" in events|delay|delay-fix|fix|clean-fix) ;; *) exit 2;;esac
[[ "$1" =~ ^[a-z0-9-]+$ ]]
dest=$PWD/rescue-virt/${1:?provide a fresh directory}
[ ! -e "$dest" ]
mkdir -m700 "$dest"
cd "$dest"
cp "$src/drivers/net/usb/usbnet.c" .
python3 - "$flavour" <<'PY'
import sys
flavour=sys.argv[1]
from pathlib import Path
p=Path('usbnet.c')
s=p.read_text()
def edit(before,after):
    global s
    assert s.count(before)==1,before
    s=s.replace(before,after)
edit('#include <linux/pm_runtime.h>',"""#include <linux/pm_runtime.h>
/* Small, read-only event trace for the single virtual CDC host NIC. */
static char ecm_lab[128];
static atomic_t ecm_pos = ATOMIC_INIT(-1);
module_param_string(trace, ecm_lab, sizeof(ecm_lab), 0444);
static void lab_event(char code)
{
    int i = atomic_inc_return(&ecm_pos);
    if (i >= 0 && i < sizeof(ecm_lab) - 1)
        ecm_lab[i] = code;
}
""")
def insert(prefix,event):
    edit(prefix, f"lab_event({event});\n\t"+prefix)
insert('retval = usbnet_status_start(dev, GFP_KERNEL);',"'S'")
insert('set_bit(EVENT_DEV_OPEN, &dev->flags);',"'O'")
insert('clear_bit(EVENT_LINK_CHANGE, &dev->flags);',"test_bit(EVENT_LINK_CARRIER_ON, &dev->flags) ? 'X' : 'c'")
insert('if (test_and_clear_bit(EVENT_LINK_CARRIER_ON, &dev->flags))',"test_bit(EVENT_LINK_CARRIER_ON, &dev->flags) ? 'P' : 'p'")
insert('if (link && !need_reset) {',"link ? 'U' : 'D'")
edit('static void __handle_link_change(struct usbnet *dev)\n{',"""static void __handle_link_change(struct usbnet *dev)
{
    lab_event(test_bit(EVENT_DEV_OPEN, &dev->flags) ? 'W' : 'w');""")
if flavour=='clean-fix':
    s=p.read_text()
if flavour.startswith('delay'):
    # Hold only the virtual host worker, just after consuming a down event.
    edit('#include <linux/module.h>','#include <linux/module.h>\n#include <linux/delay.h>')
    edit('if (!netif_carrier_ok(dev->net)) {','''if (!netif_carrier_ok(dev->net)) {
        lab_event('t');
        msleep(35);
        lab_event('T');''')
if flavour.endswith('fix'):
    # Consume the change before checking for pending carrier. Never erase
    # an IRQ that has arrived while work from an older indication ran.
    edit('clear_bit(EVENT_LINK_CHANGE, &dev->flags);','/* consumed on entry */')
    edit('if (test_and_clear_bit(EVENT_LINK_CARRIER_ON, &dev->flags))','''clear_bit(EVENT_LINK_CHANGE, &dev->flags);
    smp_mb__after_atomic();
    if (test_and_clear_bit(EVENT_LINK_CARRIER_ON, &dev->flags))''')
p.write_text(s)
PY
echo 'obj-m := usbnet.o' > Makefile
make -C "$src" O="$out" M="$dest" ARCH=arm64 LLVM=1 modules
llvm-strip -g -o host.ko usbnet.ko
modinfo -F vermagic host.ko
sha256sum host.ko
if [ "$flavour" = clean-fix ];then
 # The out-of-tree build path changes only the debug build ID after strip.
 llvm-objcopy --remove-section=.note.gnu.build-id host.ko clean-fix.ko
 sha256sum clean-fix.ko
fi
