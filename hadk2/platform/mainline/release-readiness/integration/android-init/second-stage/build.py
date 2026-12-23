#!/usr/bin/env python3
"""Build a static observer with the pinned ARM64 toolchain on CPU 0."""
import re, sys, os, fcntl, base64, subprocess, shlex, runpy
from pathlib import Path
base=Path(__file__).resolve().parent
harness=base.parent/'harness'
lib=runpy.run_path(str(harness/'compile.py'))
sha,need=lib['sha'],lib['need']
def main():
    os.umask(0o077)
    root=Path(sys.argv[1]).resolve()
    need(root.name=='halium-loops-20261219' and re.fullmatch('(?:build|replica)[0-9]+',sys.argv[2]) and os.getuid()!=0,'workspace')
    m,ext,inner,parts=lib['setup'](root)
    parts.pop('source/dispatch.c')
    name_out='replica' if sys.argv[2].startswith('replica') else 'diagnostic'
    source=base/(name_out+'.c')
    parts['source/'+source.name]=(source,sha(source.read_bytes()))
    compile_sh=(harness/'compile.sh').read_text().replace('dispatch',name_out)
    with Path(m.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        dest=root/sys.argv[2];dest.mkdir()
        for name,text in [('compile.sh',compile_sh),('inside.sh',inner.replace('dispatch',name_out))]:
            f=dest/name;f.write_text(text)
            parts[name]=f,sha(text.encode())
        for f,pin in parts.values():need(not f.is_symlink() and m.digest(f)==pin,f)
        checks=''.join(pin+'  '+k+'\n' for k,(_,pin) in sorted(parts.items())).encode()
        (dest/'inputs.sha256').write_bytes(checks)
        script=ext.replace('MANIFEST_PIN',sha(checks)).replace('dispatch',name_out)
        (dest/'invoke.sh').write_text(script)
        for f in ('invoke.sh','inside.sh','compile.sh'):subprocess.run(['sh','-n',dest/f],check=True)
        args=m.transport(Path(sys.argv[3]))+[shlex.join(['sh','-c',script])]
        r=m.send_paced(args,{**{k:f for k,(f,_) in parts.items()},'inputs.sha256':dest/'inputs.sha256'},dest)
        text=r.stdout.decode(errors='replace')
        pat=rf'^output_begin={name_out}\n([A-Za-z0-9+/=\n]+?)^output_end={name_out}\n'
        data=re.findall(pat,text,re.M)
        log=re.sub(pat,f'returned={name_out}\n',text,flags=re.M)+r.stderr.decode(errors='replace')+f'exit={r.returncode}\n'
        need('output_begin' not in log,'transfer')
        (dest/'build.log').write_text(log)
        print(log[-1650:])
        need(r.returncode==0 and 'private_build_cleaned=yes|rc=0' in log and len(data)==1,'build')
        raw=base64.b64decode(''.join(data[0].split()),validate=True)
        need(len(raw)<960000 and log.splitlines().count(sha(raw)+'  '+name_out)==2,'hash')
        (dest/name_out).write_bytes(raw)
if __name__=='__main__':main()
