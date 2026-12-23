"""Build a private, empty-root transaction and its expected states. No VM."""
from receive import *
import tempfile
from rpmfiles import read_package, files as rpm_files
# Linux /proc/self/status CapBnd on this kernel has 41 bits. Retain only file
# ownership, DAC, credential, chroot and file-capability operations for rpm.
CAP_NAMES = ('chown dac_override dac_read_search fowner fsetid kill setgid setuid setpcap '+
             'linux_immutable net_bind_service net_broadcast net_admin net_raw ipc_lock ipc_owner '+
             'sys_module sys_rawio sys_chroot sys_ptrace sys_pacct sys_admin sys_boot sys_nice '+
             'sys_resource sys_time sys_tty_config mknod lease audit_write audit_control setfcap '+
             'mac_override mac_admin syslog wake_alarm block_suspend audit_read perfmon bpf checkpoint_restore').split()
KEEP={0,1,3,4,6,7,18,31}
def sha_lines(entries):
    return ''.join(sha(b)+'  '+k+'\n' for k,b in sorted(entries.items())).encode()
def text_lines(rows):return ''.join(s+'\n' for s in rows).encode()
def catalog(d):
    target=directory(d)
    prev=target.parent/'standalone-20261219'
    packages,pins,_=recipe(d)
    install=checked(target/'clean-inputs/install.sh','cfb25568b4cda5982245c7ec4843ed915f2b84e69a59af0e14c7f5e254a31f79').decode()
    bootstrap=checked(here.parent/'standalone/bootstrap.sh','9979e25279f145874a47a7b7d1844f0a6fde1defd7be0c04d8c67755ff1efb1e').decode()
    tools=bootstrap.split('for name in ')[1].split(';do')[0].split()
    need(len(tools)==len(set(tools))==29,'bootstrap')
    ref=checked(prev/'results/standalone/root3-report/installed.tsv','dd66de7a3044ace1324c96cf44e1a4d8507281a5f877cbdd74be023199e2a3bf')
    keys=[line for line in ref.decode().splitlines() if line.startswith('gpg-pubkey\t')]
    rows=pins['expected.tsv'].decode().splitlines()
    info={s.split('\t')[0]:s for s in rows}
    byname={r['name']:r for r in json.loads(checked(target/'clean-inputs/inventory.json',PIN))['assembly']}
    ids={name:r['sha256']+'.rpm' for name,r in byname.items()}
    inv={v:k for k,v in ids.items()}
    need(len(keys)==2 and len(info)==len(byname)==795 and info.keys()==byname.keys(),'names')
    groups={}
    for label in ['core','extras','board']:
        groups[label]=[inv[key] for key in pins[label+'.lst'].decode().splitlines()]
    def group(pat):return install.split('\n  '+pat,1)[1].split(')\n',1)[0].split('|')
    early=group('busybox|');early.insert(0,'busybox')
    manager=group('audit-libs|');manager.insert(0,'audit-libs')
    need(len(early)==16 and len(manager)==58,'stage definitions')
    order=dict(early=[n for n in groups['core'] if n in early],manager=[n for n in groups['core'] if n in manager],
               core=[n for n in groups['core'] if n not in early+manager],extras=groups['extras'],installed=groups['board'])
    names=sum(order.values(),[])
    need(list(map(len,order.values()))==[16,58,646,32,43] and len(set(names))==len(names)==795,'coverage')
    # This repository's keys are imported only inside the new test root.
    items={'public.tsv':text_lines(keys),'bootstrap.lst':text_lines('data/'+ids[n] for n in tools),
           'accounts.sh':install.split("<<'ACCOUNTS'\n",1)[1].split('\nACCOUNTS\n')[0].encode()+b'\n',
           'radio.sh':checked(d.parent/'integration-20261219/radio.sh','450f2982195c7c6b0cfd379cf536d1c68f9c977985a4938e0c3bae400a16b46f'),
           'busybox':checked(d.parent/'early-log-20261219/staged/busybox','52151e7f322f926b64049cdaa1410dc3ea6485525e0624b05813791c219ae933'),
           'start.tsv':b''}
    items['preflight.lst']=text_lines('/packages/'+ids[n] for n in groups['core']+groups['extras']+groups['board'])
    installed=[]
    for stage,members in order.items():
        items[stage+'.lst']=text_lines('/packages/'+ids[n] for n in members)
        installed.extend(info[n] for n in members)
        items[stage+'.tsv']=text_lines(sorted(installed+(keys if stage in ['extras','installed'] else [])))
    need(len(items['installed.tsv'].splitlines())==797 and len(packages)==795,'totals')
    return items,pins,order,byname

def archive_id(d):
    log=(d/'input1/run.log').read_text()
    tag,=re.findall(r'^input=(mbl-clean9[.]\w{8})$',log,re.M)
    need(log.startswith('boot='+LIVE+'|container=1445\n') and re.fullmatch(r'mbl-clean9[.][a-zA-Z0-9]{8}',tag),'cache')
    return tag

def generated(d,mode):
    need(mode in ('verify','install','combined'),'mode')
    cache=archive_id(d)
    items,pins,order,records=catalog(d)
    if mode=='combined':
        from merge import extra
        items.update(extra(d))
    body=(here/'isolate.sh').read_text()
    need(len(CAP_NAMES)==41 and CAP_NAMES[18]=='sys_chroot' and CAP_NAMES[31]=='setfcap','capability map')
    drop=','.join('cap_'+v for i,v in enumerate(CAP_NAMES) if i not in KEEP)
    mask='%016x'%sum(1<<i for i in KEEP)
    body=body.replace('CACHE_ID',cache).replace('DROP_CAPS',drop).replace('EXPECTED_MASK',mask)
    need('db -U "$@"' in body and '--importdb' not in body and '--noscripts' not in body.split('rc=0;run /usr/bin/rpm -Va')[0]
          and '--notriggers' not in body and '--nodeps' not in body and '/usr/bin/rpm --root /target' in body,'real transactions')
    items['isolate.sh']=body.encode()
    items['SHA256SUMS']=sha_lines(items)
    cmd=(here/'admit.sh').read_text()+(here/'run.sh').read_text().replace('CACHE_ID',cache).replace(
        'INPUT_HASH',sha(pins['inputs.sha256'])).replace('TEST_MODE',mode).replace('MANIFEST_PIN',sha(items['SHA256SUMS']))
    for code in [cmd.encode()]+[v for k,v in items.items() if k.endswith('.sh')]:
        subprocess.run(['sh','-n'],input=code,check=True,timeout=3)
    return cmd,items

def run(d,mode,name,binding):
    need(re.fullmatch(r'case[0-9]+',name),'test label')
    live=(d/'input1/run.log').read_text()
    need(live.endswith('result=0|cache=1\nphone_exit=0\n') and 'files=795|input_sha=' in live,'incomplete stage')
    cmd,items=generated(d,mode)
    dest=d/name;dest.mkdir()
    m=tool()
    with Path(m.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        for key in ['SHA256SUMS','isolate.sh','accounts.sh','radio.sh','installed.tsv','combined.sh','validate.sh','android.sh','prepare-files.sh','layers.sh','publish-test.sh','test-storage.sh','configure.sh','roundtrip.sh','previous.tsv','previous.digests','installed.digests']:
            if key in items:(dest/key).write_bytes(items[key])
        (dest/'invoke.sh').write_text(cmd)
        # Small control files only. Keep the already verified 795 RPMs in RAM.
        # Bound the lifetime of the transaction by both remote and local timers.
        args=m.transport(binding)+[shlex.join(['sh','-c',cmd])]
        started=time.monotonic()
        with (dest/'run.log').open('xb') as logs,subprocess.Popen(args,stdin=subprocess.PIPE,stdout=logs,stderr=subprocess.STDOUT,bufsize=0) as proc:
            paced=Pace(proc.stdin.fileno())
            try:
                with tarfile.open(fileobj=paced,mode='w|',bufsize=65536,format=tarfile.USTAR_FORMAT) as t:
                    for k,b in sorted(items.items()):
                        need(re.fullmatch(r'[A-Za-z0-9_.@+/-]+',k) and not k.startswith('/') and '..' not in k,'path')
                        item=tarfile.TarInfo(k);item.size=len(b);item.mode=0o600
                        t.addfile(item,io.BytesIO(b))
                proc.stdin.close()
                elapsed=time.monotonic()-started
                rec=dict(mode=mode,bytes=paced.total,limit=RATE,elapsed=round(elapsed,2),digest=paced.token.hexdigest())
                (dest/'control.json').write_text(json.dumps(rec,sort_keys=True)+'\n')
                print(rec,flush=True)
                rc=proc.wait(timeout=620)
            except BrokenPipeError:rc=proc.wait(timeout=28) or 95
            except BaseException:
                if proc.poll() is None:proc.kill()
                raise
            logs.write(('phone_exit='+str(rc)+'\n').encode())
            return rc
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--check':
        s,items=generated(d,sys.argv[3])
        print(sha(s.encode()),sha(items['SHA256SUMS']),len(items))
        print([(k,len(v.splitlines())) for k,v in items.items() if k.endswith('.lst')])
    else:
        need(sys.argv[1]=='--in-memory' and len(sys.argv)==6,'--in-memory DIR MODE caseN BINDING')
        sys.exit(run(d,sys.argv[3],sys.argv[4],Path(sys.argv[5])))
