#!/usr/bin/env python3
"""Prepare the minimal coordinated six-RPM runtime update from pinned BSO
packages and the one fixed, fully built library. Local engineering use only."""
from pathlib import Path
import subprocess as sp, os, shutil, tempfile, json, re, sys
from abi import check,digest,cmd,collect

old='1.14.1.bso'
new=old+'.marble1'
target=Path('usr/lib64/libhybris-platformcommon.so.1.0.0')
epoch=1774483200
def meta(p,fmt):return cmd('rpm','-qp','--qf',fmt,p)
def spec(p,arg):return set(cmd('rpm','-qp',arg,p).splitlines())
def requires(p):
    return {r for r in spec(p,'--requires') if not r.startswith('rpmlib(')}
def relabel(rows):
    return {r.replace('0.0.5.58-'+old,'0.0.5.58-'+new) for r in rows}
def paths(p):
    s=meta(p,'[%{FILENAMES}|%{FILEMODES:octal}|%{FILEFLAGS}|%{FILEUSERNAME}|%{FILEGROUPNAME}|%{FILELINKTOS}|%{FILEDIGESTS}\n]')
    out={}
    for line in s.splitlines():
        filename,mode,flags,user,group,link,h=line.split('|')
        check(user==group=='root' and filename.startswith('/usr/') and '..' not in filename,filename)
        check(flags in ('0','128') and filename not in out,filename)
        out[filename]=(mode,flags,link,h)
    return out
def package(p,source,build,d,out):
    name=meta(p,'%{NAME}')
    check(p.name==name+'-0.0.5.58-'+old+'.aarch64.rpm',p)
    check(not spec(p,'--triggers') and not spec(p,'--filetriggers'),p)
    check(spec(p,'--scripts')=={'postinstall program: /sbin/ldconfig','postuninstall program: /sbin/ldconfig'},p)
    d=d/name;d.mkdir()
    payload=d/'payload';files=[]
    entries=paths(p)
    for f,(mode,flags,link,h) in entries.items():
        dest=payload/f[1:];src=source/f[1:]
        dest.parent.mkdir(parents=True,exist_ok=True)
        control='%license ' if flags=='128' else ''
        if mode.startswith('4'):
            check(src.is_dir(),f);dest.mkdir(exist_ok=True)
            control='%dir '
        elif link:
            check(src.is_symlink() and os.readlink(src)==link,f)
            dest.symlink_to(link)
        else:
            check(digest(src)==h and not src.is_symlink(),f)
            if Path(f[1:])==target:
                src=build/target
                entries[f]=(mode,flags,link,digest(src))
            shutil.copyfile(src,dest)
        if not link:dest.chmod(int(mode,8)&0o7777)
        files.append(control+f)
    for item in payload.rglob('*'):os.utime(item,(epoch,epoch),follow_symlinks=False)
    lines=['Name: '+name,'Version: 0.0.5.58','Release: '+new,'ExclusiveArch: aarch64',
           'Summary: '+meta(p,'%{SUMMARY}'),'License: '+meta(p,'%{LICENSE}'),
           '%global debug_package %{nil}','%global _build_id_links none','%global __os_install_post %{nil}']
    for field,flag in [('Obsoletes','--obsoletes'),('Conflicts','--conflicts')]:
        lines.extend(field+': '+r for r in sorted(spec(p,flag)))
    for item in sorted(relabel(requires(p))):
        if item.startswith('libhybris') and ' = ' in item or item=='wayland-egl':
            lines.append('Requires: '+item)
    for item in sorted(spec(p,'--provides') & {'libEGL','libGLESv2'}):lines.append('Provides: '+item)
    lines += ['%description','Marble engineering build with the platformcommon gralloc dependency.',
              '%install','mkdir -p %{buildroot}','cp -a %{_sourcedir}/payload/. %{buildroot}/',
              '%post -p /sbin/ldconfig','%postun -p /sbin/ldconfig','%files',*files]
    source_spec=out/'specs'/(name+'.spec')
    source_spec.write_text('\n'.join(lines)+'\n')
    args=['rpmbuild','-bb']
    for opt in ['_buildhost marble-hadk','_topdir '+str(d/'rpmbuild'),'_sourcedir '+str(d),'_binary_payload w6.zstdio',
                'clamp_mtime_to_source_date_epoch 1','use_source_date_epoch_as_buildtime 1']:
        args+=['--define',opt]
    with (out/'logs'/(name+'.log')).open('wb') as stream:
        sp.run([*args,source_spec],stdout=stream,stderr=sp.STDOUT,check=True)
    pkg=d/'rpmbuild/RPMS/aarch64'/(name+'-0.0.5.58-'+new+'.aarch64.rpm')
    check(entries==paths(pkg),name+' payload')
    check(meta(pkg,'%{NEVRA}')+'.rpm'==pkg.name,pkg)
    for arg in ('--provides','--conflicts','--obsoletes','--scripts','--triggers','--filetriggers'):
        check(relabel(spec(p,arg))==spec(pkg,arg),(name,arg,relabel(spec(p,arg))^spec(pkg,arg)))
    r=relabel(requires(p))
    if name=='libhybris':r.add('libgralloc.so.1()(64bit)')
    check(r==requires(pkg),(name,r-requires(pkg),requires(pkg)-r))
    sp.run(['rpm','-K','--nosignature',pkg],check=True)
    shutil.copyfile(pkg,out/'new'/pkg.name)
    return dict(nevra=pkg.stem,old=meta(p,'%{SHA1HEADER}'),sha256=digest(pkg),file_count=len(entries),requires=sorted(r))
def main():
    os.environ.update(LC_ALL='C',TZ='UTC',SOURCE_DATE_EPOCH=str(epoch),OMP_NUM_THREADS='1')
    out=Path(sys.argv[2]).resolve()
    check(out.parent==Path.cwd() and not out.exists(),out)
    for part in ['new','logs','specs']:(out/part).mkdir(parents=True)
    inputs={}
    for l in Path('stock.lock').read_text().splitlines():
        h,url=l.split();p=Path('stock')/Path(url).name
        check(digest(p)==h,p);inputs[meta(p,'%{NAME}')]=p
    check(len(inputs)==6,'expected 6 packages')
    with tempfile.TemporaryDirectory(dir=Path.cwd()) as td:
        d=Path(td).resolve();source=d/'original';source.mkdir()
        for p in inputs.values():
            b=sp.check_output(['rpm2cpio',p])
            sp.run(['cpio','-idm','--no-absolute-filenames','--quiet'],input=b,cwd=source,check=True)
        build=Path(sys.argv[1])/'payload'
        scan=collect(source,build)
        (out/'full-abi.json').write_text(json.dumps(scan,sort_keys=True,indent=2)+'\n')
        row=scan['files'][str(target)]
        check(row['exports']==56 and row['libs_gain']==['libgralloc.so.1'] and not row['libs_loss'],'gralloc linkage')
        for key in ('exports_gain','exports_loss','changed','imports_gain','imports_loss'):check(not row[key],key)
        check(row['old']=='58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb',row)
        records={n:package(p,source,build,d,out) for n,p in inputs.items()}
        runtime=d/'runtime';shutil.copytree(source,runtime,symlinks=True)
        shutil.copyfile(build/target,runtime/target)
        abi=collect(source,runtime)
        check(len([k for k,v in abi['files'].items() if v['old']!=v['new']])==1,abi)
        check(abi['exports']==2582,'unexpected symbol count')
        (out/'runtime-abi.json').write_text(json.dumps(abi,sort_keys=True,indent=2)+'\n')
        (out/'records.json').write_text(json.dumps(records,sort_keys=True,indent=2)+'\n')
        print('hybris_rpms=verified|packages=6|files=%d|elf_changed=1|exported_names_and_types=2582|new_needed=libgralloc.so.1'%sum(r['file_count'] for r in records.values()))
if __name__=='__main__':main()
