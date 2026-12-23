"""Check the restored tree including link targets, hard links and xattrs."""
from pathlib import Path
from collections import Counter
import os,sys,stat,hashlib,json
def audit(root):
    result={};bound={}
    for folder,dirs,files in os.walk(root,followlinks=False):
        p=Path(folder)
        for file in ([p] if p==root else [])+[p/n for n in dirs+files]:
            k=str(file.relative_to(root))
            st=file.lstat()
            kind=stat.S_IFMT(st.st_mode)
            if not (stat.S_ISLNK(kind) or stat.S_ISREG(kind) or stat.S_ISDIR(kind)):raise ValueError('unexpected device')
            symlink=stat.S_ISLNK(kind)
            target=os.readlink(file) if symlink else None
            attrs={a:hashlib.sha256(os.getxattr(file,a,follow_symlinks=False)).hexdigest() for a in os.listxattr(file,follow_symlinks=False)}
            result[k]=[kind,stat.S_IMODE(st.st_mode),st.st_uid,st.st_gid,target,attrs]
            if stat.S_ISREG(kind) and st.st_nlink>1:bound.setdefault(st.st_ino,[]).append(k)
    return result,sorted(sorted(names) for names in bound.values())
def main(a,b,part):
    left,h1=audit(a);right,h2=audit(b)
    if set(left)!=set(right) or h1!=h2:raise ValueError('path or link sets differ')
    deltas=Counter()
    for name,x in left.items():
        y=right[name]
        if x==y:continue
        if stat.S_ISLNK(x[0]) and x[:1]+x[2:]==y[:1]+y[2:] and y[1]==0o777:
            deltas[format(x[1],'o')+'->777']+=1
        else:raise ValueError((name,x,y))
    print(json.dumps(dict(part=part,entries=len(left),symlinks=sum(stat.S_ISLNK(x[0]) for x in left.values()),
        symlink_mode_normalizations=deltas,xattrs=sum(len(x[5]) for x in left.values()),hardlink_groups=len(h1)),sort_keys=True))
if __name__=='__main__':main(Path(sys.argv[1]),Path(sys.argv[2]),sys.argv[3])
