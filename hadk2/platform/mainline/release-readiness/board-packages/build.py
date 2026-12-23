#!/usr/bin/env python3
"""Reconstruct board packages only in a private AArch64 Linux build tree.
No RPM transactions or scriptlets run here. Inputs include proprietary assets.
"""
import time
import base64, json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path
from prepare import ABI, REV, FIX_DEFAULTS, V, check, digest, sha

BASE = 'droid-config-halium-marble'
TAG = '.'+ABI+'.'+REV
EPOCH = 1796083200
KREQ = 'kernel-uname-r(' + V + ')'
SUFFIX = {'pre':'PREIN','post':'POSTIN','preun':'PREUN','postun':'POSTUN'}
def query(p, fmt):
    return subprocess.check_output(['rpm','-qp','--qf',fmt,p],text=True)
def specs(p, switch):
    return set(subprocess.check_output(['rpm','-qp',switch,p],text=True).splitlines())
def fields(p, kind):
    fmt='[%{'+kind+'NAME}|%{'+kind+'FLAGS}|%{'+kind+'FLAGS:depflags}|%{'+kind+'VERSION}\n]'
    for l in query(p,fmt).splitlines():
        name,flags,op,version=l.split('|')
        yield name,int(flags),op,version
def dep(name,op,v):
    return name+(' '+op+' '+v if op else '')
def shellcode(p, *, migrate=False):
    # Preserve the device's checks and ordering. Do not touch *any* old kernel
    # paths. The new kernel package already carries a verified depmod index.
    out={}
    for key,tag in [*SUFFIX.items(),('posttrans','POSTTRANS')]:
        tool=query(p,'%{'+tag+'PROG}')
        body=query(p,'%{'+tag+'}')
        if tool=='(none)':
            check(body=='(none)',(p,key));continue
        check(tool in ('/bin/sh','/sbin/ldconfig'),tool)
        if body=='(none)':
            check(tool=='/sbin/ldconfig',p);body=''
        if migrate and p.name.startswith('adaptation-marble-halium-fingerprint-'):
            if key=='post':
                check(body.count('systemctl enable ')==1,body)
                body=body[body.index('systemctl enable '):]
            if key=='postun':
                check(body.startswith('if [ -x /sbin/depmod ];'),body)
                body=body.split('\n',1)[1]
        check('7.2.8' not in body,(p,key))
        if tool=='/bin/sh':subprocess.run(['sh','-n'],input=body,text=True,check=True)
        out[key]=(tool,body.rstrip())
    return out

def halium(d):
    # Reconstruct the eight exact files of 0.1-5. Exclude the live /run bind
    # mount and use the static android.conf matching the RPM header.
    record={}; take=False;root=d/'template'
    logs=Path('config.log').read_text().splitlines()
    scripts={}
    for l in logs:
        if l.startswith('static|'):
            _,path,h,b=l.split('|')
            contents=base64.b64decode(b,validate=True)
            check(sha(contents)==h and path.startswith('/usr/bin/droid/'),path)
            subprocess.run(['sh','-n'],input=contents,check=True)
            scripts[path]=contents
    check(len(scripts)==2,'startup sources')
    for line in Path('packages.log').read_text().splitlines():
        if line.startswith('pkg|'):take=line.split('|')[1]==BASE
        elif take and line.startswith('file|'):
            _,f,mode,user,group,h,link,flags=line.split('|')
            check(not link and user==group=='root' and f.startswith('/') and '..' not in f,f)
            dest=root/f[1:]
            if mode.startswith('4'):dest.mkdir(parents=True,exist_ok=True)
            else:
                dest.parent.mkdir(exist_ok=True,parents=True)
                if f in scripts:dest.write_bytes(scripts[f])
                else:shutil.copyfile(Path('sparse')/f[1:],dest)
                check(digest(dest)==h,f)
            record[f]=dict(mode=mode,user=user,group=group,hash=h,link=link,flags=int(flags))
    check(len(record)==14 and sum(bool(f['hash']) for f in record.values())==8,record.keys())
    req=[l[8:] for l in logs if l.startswith('require|') and not l.startswith(('require|rpmlib(','require|config('))]
    check(len(req)==9 and '/bin/sh' in req,req)
    return record,root,req
def stage(source,root,paths):
    rows=[]
    for f,e in sorted(paths.items()):
        check(re.fullmatch(r'/[A-Za-z0-9_./,+@:=~-]+',f) and '..' not in Path(f).parts,f)
        dest=root/f[1:]
        p=source/f[1:]
        check(e['user']==e['group'] and e['user'] in ('root','radio'),f)
        flags={0:'',17:'%config(noreplace) ',1:'%config ',2:'%doc ',128:'%license ',4096:'%artifact '}[e['flags']]
        mode=e['mode']
        dest.parent.mkdir(parents=True,exist_ok=True)
        if mode.startswith('4'):
            check(p.is_dir() and not p.is_symlink(),f)
            dest.mkdir(exist_ok=True);flags+='%dir '
        elif mode.startswith('12'):
            check(p.is_symlink() and os.readlink(p)==e['link'],f)
            dest.symlink_to(e['link'])
        else:
            check(mode.startswith('10') and p.is_file() and not p.is_symlink(),f)
            shutil.copyfile(p,dest)
        if not dest.is_symlink():dest.chmod(int(mode,8)&0o7777)
        permissions='-' if dest.is_symlink() else mode[-4:]
        rows.append(flags+'%attr('+permissions+','+e['user']+','+e['group']+') '+f)
    for p in root.rglob('*'):os.utime(p,(EPOCH,EPOCH),follow_symlinks=False)
    return rows
def generate(name,d,src,paths,info,versions,output,base_req):
    work=d/name;work.mkdir()
    version,release,arch=versions[name]
    rpmname=name+'-'+version+'-'+release+'.'+arch
    script={}; lines=[]; requires=set();provides=set();conflicts=set()
    if name==BASE:
        license='GPL-2.0-only'
        requires=set(base_req)
    else:
        p=Path('inputs')/(info['nevra']+'.rpm')
        check(digest(p)==info['sha256'] and query(p,'%{SHA1HEADER}')==info['header'],name)
        license=query(p,'%{LICENSE}')
        check(not specs(p,'--triggers') and not specs(p,'--filetriggers') and not specs(p,'--obsoletes'),name)
        check(query(p,'%{PRETRANS}|%{POSTTRANS}')=='(none)|(none)',name)
        script=shellcode(p,migrate=True)
        for n,flags,op,v in fields(p,'REQUIRE'):
            if flags&((1<<24)|(1<<28)):continue # autogenerated rpmlib + config
            if flags&256:continue # interpreter added by rpm
            if n in versions and op=='=':
                ver,rel,_=versions[n]
                check(v+TAG==ver+'-'+rel,(n,v))
                v+=TAG
            if flags&512:
                check(n=='shadow-utils' and not op,n)
                lines.append('Requires(pre): '+n)
            else:requires.add(dep(n,op,v))
        for n,flags,op,v in fields(p,'PROVIDE'):
            if n in (name,name+'(aarch-64)') or flags&(1<<28):continue
            provides.add(dep(n,op,v))
        conflicts=specs(p,'--conflicts')
        requires.add(KREQ)
        if name=='adaptation-marble-halium-official-std':
            if FIX_DEFAULTS:
                requires.add('dconf')
                script['posttrans']=('/bin/sh',Path('display-posttrans.sh').read_text().rstrip())
                script['postun']=('/bin/sh','if [ "$1" -eq 0 ];then dconf update;fi')
            requires.update(('droid-config-halium','/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc'))
    for tag,values in [('Requires',requires),('Provides',provides),('Conflicts',conflicts)]:
        lines += [tag+': '+v for v in sorted(values)]
    files=stage(src,work/'payload',paths)
    spec=['Name: '+name,'Version: '+version,'Release: '+release,'License: '+license,
          'Summary: Marble engineering rebuild of '+name,'AutoReqProv: no',
          'BuildArch: noarch' if arch=='noarch' else 'ExclusiveArch: aarch64',
          '%global debug_package %{nil}','%global _build_id_links none','%global __os_install_post %{nil}',
          *lines,'%description','Private board integration build for offline system assembly.',
          '%install','mkdir -p %{buildroot}','cp -a %{_sourcedir}/payload/. %{buildroot}/']
    for key,(tool,body) in script.items():
        spec+=['%'+key+' -p '+tool,body.replace('%','%%')]
    spec+=['%files',*files]
    specfile=output/'specs'/(name+'.spec')
    specfile.write_text('\n'.join(spec)+'\n')
    args=['rpmbuild','-bb']
    for arg in ['_topdir '+str(work/'rpm'),'_sourcedir '+str(work),'_buildhost marble-hadk',
                '_binary_payload w6.zstdio','clamp_mtime_to_source_date_epoch 1',
                'use_source_date_epoch_as_buildtime 1','_smp_build_ncpus 1']:
        args+=['--define',arg]
    log=output/'logs'/(name+'.log')
    with log.open('wb') as stream:
        rc=subprocess.run([*args,specfile],stdout=stream,stderr=subprocess.STDOUT)
    check(rc.returncode==0,log)
    built=work/'rpm/RPMS'/arch/(rpmname+'.rpm')
    subprocess.run(['rpm','-K','--nosignature',built],check=True,stdout=subprocess.DEVNULL)
    check(query(built,'%{NEVRA}')==rpmname,name)
    check(shellcode(built)==script,name+' scripts')
    got=query(built,'[%{FILENAMES}|%{FILEMODES:octal}|%{FILEUSERNAME}|%{FILEGROUPNAME}|%{FILEDIGESTS}|%{FILELINKTOS}|%{FILEFLAGS}\n]').splitlines()
    check(len(got)==len(paths),(name,len(got),len(paths)))
    for l in got:
        path,mode,user,group,h,link,flags=l.split('|')
        old=paths[path]
        want=digest(src/path[1:]) if mode.startswith('10') else ''
        check((mode,user,group,h,link,int(flags))==(old['mode'],old['user'],old['group'],want,old['link'],old['flags']),l)
    r=specs(built,'--requires')
    r={v for v in r if not v.startswith(('rpmlib(','config('))}
    expected=requires|{e[0] for e in script.values()}
    if 'Requires(pre): shadow-utils' in lines:expected.add('shadow-utils')
    check(r==expected,(name,r^expected))
    got={v for v in specs(built,'--provides') if not v.startswith((name+' = ',name+'(aarch-64) = ','config('))}
    check(got==provides and specs(built,'--conflicts')==conflicts,(name,got^provides))
    shutil.copyfile(built,output/('base' if name==BASE else 'board')/built.name)
    return dict(nevra=rpmname,sha256=digest(built),size=built.stat().st_size,paths=len(paths),scripts=len(script),
                requires=sorted(r),provides=sorted(got),conflicts=sorted(conflicts))
def main():
    os.environ.update(LC_ALL='C',TZ='UTC',SOURCE_DATE_EPOCH=str(EPOCH),OMP_NUM_THREADS='1',
                      OMP_THREAD_LIMIT='1',MAKEFLAGS='-j1',ZSTD_NBTHREADS='1',RPM_BUILD_NCPUS='1')
    check(os.uname().machine=='aarch64','AArch64 Linux only')
    output=Path(sys.argv[1]).resolve()
    check(output.parent==Path.cwd() and not output.exists(),output)
    subprocess.run(['sha256sum','-c','--quiet','pin.sha256' if ABI=='hadk1' else ('display.sha256' if FIX_DEFAULTS else 'power.sha256')],check=True)
    for part in ('specs','logs','base','board'): (output/part).mkdir(parents=True)
    packages=json.loads(Path('inputs.json').read_text())
    owners=json.loads(Path('owners.json').read_text())
    check(len(packages)==40 and set(packages)==set(owners),'inventory')
    versions={BASE:('0.1','5.recovered1','noarch')}
    for n,p in packages.items():
        evr,arch=p['nevra'][len(n)+1:].rsplit('.',1)
        v,rel=evr.split('-')
        versions[n]=v,rel+TAG,arch
    with tempfile.TemporaryDirectory(dir=Path.cwd()) as t:
        temp=Path(t).resolve()
        owners[BASE],template,req=halium(temp)
        def build(n):
            return generate(n,temp,template if n==BASE else Path('staged'),owners[n],packages.get(n),versions,output,req)
        records={}
        for name in versions:
            if records:time.sleep(1)
            records[name]=build(name)
    (output/'packages.json').write_text(json.dumps(records,indent=2,sort_keys=True)+'\n')
    print('board_rpms=verified|packages=%d|paths=%d|scriptlets=%d'%(len(records),sum(v['paths'] for v in records.values()),sum(v['scripts'] for v in records.values())))
if __name__=='__main__':main()
