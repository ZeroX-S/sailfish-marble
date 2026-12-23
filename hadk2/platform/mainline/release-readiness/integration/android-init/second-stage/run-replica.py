#!/usr/bin/env python3
"""Rehearse only donor metadata repair. Source trees are separate read-only mounts."""
from pathlib import Path
import os,sys,shlex,subprocess,re,fcntl
from runner import build,need,checked,change,src
BIN='4b531e7522b02ad3311b168d0a6beee05522a0e7c2930c9073765b8adc99c6cb'
def recipe():
    orig=checked(src/'donor-metadata.sh','1fb78ae700e625370b2768f5f5e36da7595938ad9a25f40dc2c3655742680d6e').decode()
    fields=orig[orig.index(' manifest(){'):orig.index(' echo "metadata_start=')]
    cmd=orig[:orig.index('(\n cd "$target"')]+fields+(src/'replica.inc').read_text()+orig[orig.index(' umount "$target"'):]
    caps=('chown dac_override dac_read_search fowner fsetid kill setgid setuid setpcap linux_immutable net_bind_service net_broadcast net_admin '
          'net_raw ipc_lock ipc_owner sys_module sys_rawio sys_chroot sys_ptrace sys_pacct sys_admin sys_boot sys_nice sys_resource '
          'sys_time sys_tty_config mknod lease audit_write audit_control setfcap mac_override mac_admin syslog wake_alarm block_suspend '
          'audit_read perfmon bpf checkpoint_restore').split()
    drop=','.join('cap_'+x for x in caps if x not in {'chown','dac_override','fowner','sys_chroot'})
    need(len(caps)==41 and len(drop.split(','))==37,'capabilities')
    cmd=change(cmd,'DROP_NAMES',drop)
    cmd=change(cmd,'BINARY_PIN',BIN)
    cmd=change(cmd,'[ "$(id -u):$(uname -r)" = 0:7.2.8 ]', '''[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]''')
    cmd=change(cmd,'''trap 'rmdir "$tmp"' EXIT''','''trap 'rm -f "$tmp/replica";rmdir "$tmp"' EXIT
"$bb" timeout -k 1 9 tar -xf - -C "$tmp"
echo "'''+BIN+'''  $tmp/replica"|sha256sum -c -
[ "$(stat -c %u:%g:%a "$tmp/replica")" = 0:0:600 ]''')
    cmd=change(cmd,'''sh -es -- "$tmp" "$r" "$bb"''','''sh -es -- "$tmp/rd" "$r" "$bb" "$tmp/lab"''')
    cmd=change(cmd,'mount --make-rprivate /','''mount --make-rprivate /
p=${target%/rd}
case "$p" in /run/mbl-input10.????????);;*)exit 35;;esac
[ "$4" = "$p/lab" ] && [ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount -t tmpfs -o size=16m,nosuid,nodev,mode=0700 tmpfs "$p"
mkdir -m700 "$target" "$4"
cat <&3 > "$4/replica"
exec 3<&-
echo "'''+BIN+'''  $4/replica"|sha256sum -c -''')
    cmd=change(cmd," <<'EOF'",''' 3<"$tmp/replica" <<'EOF' ''').replace("<<'EOF' \n","<<'EOF'\n")
    cmd=change(cmd,'[ -z "$(ls -A "$tmp")" ]','''[ "$(ls -A "$tmp")" = replica ] && [ ! -L "$tmp/replica" ] && [ -f "$tmp/replica" ]
rm -f "$tmp/replica"
[ -z "$(ls -A "$tmp")" ]''')
    need('mount --make-rprivate /' in cmd and 'chroot "$1" /helper' in cmd and '/dev/block' not in cmd,'boundaries')
    subprocess.run(['sh','-n'],input=cmd,text=True,check=True)
    return cmd
def run(d,label,binding):
    need(d.name=='halium-loops-20261219' and re.fullmatch('attributes[0-9]+',label) and os.getuid()!=0,'path')
    cmd=recipe()
    blob=d/'replica1/replica';checked(blob,BIN)
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        dest=d/label;dest.mkdir()
        (dest/'run.sh').write_text(cmd)
        args=build.transport(binding)+[shlex.join(['sh','-c',cmd])]
        result=build.send_paced(args,{'replica':blob},dest)
        log=(result.stdout+result.stderr).decode(errors='replace')+f'phone_exit={result.returncode}\n'
        (dest/'run.log').write_text(log)
        print(log[-2260:])
        return result.returncode
if __name__=='__main__':
    os.umask(0o077)
    if len(sys.argv)==1:print(recipe(),end='')
    else:sys.exit(run(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3])))
