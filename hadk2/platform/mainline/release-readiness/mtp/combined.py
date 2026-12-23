"""Assemble one bounded tmpfs test for the existing, boot-pinned uploader."""
from pathlib import Path
import sys
here=Path(__file__).resolve().parent
src=(here/'phone-tmp.sh').read_text()
marker='db -e --test "$package"'
assert src.count(marker)==1
extra="""cat > "$w/phone-view" <<'VIEW'
"""+(here/'phone-view.sh').read_text()+"""VIEW
"$bb" timeout -k 3 28 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh "$w/phone-view"
[ ! -e "$root/usr/bin/sh" ] && [ ! -e "$root/usr/sbin/usb_moded" ] || exit 45
"""
print(src.replace(marker,extra+marker),end='')
