#!/usr/bin/env python3
"""Exercise the original and modified timeout conversion with the same microsecond inputs."""
import hashlib,sys,subprocess,tempfile,json
from pathlib import Path
here=Path(__file__).resolve().parent
def check(ok,why):
    if not ok:raise ValueError(why)
def main(src):
    old=src.read_text()
    check(hashlib.sha256(src.read_bytes()).hexdigest()==SOURCE,'upstream module')
    def part(txt):
        i=txt.index('    /* convert from monotonic time stamp to delay */')
        j=txt.index('    /* check time to next timed alarm',i)
        return txt[i:j]
    with tempfile.TemporaryDirectory() as scratch:
        d=Path(scratch);(d/'modules').mkdir()
        f=d/'modules/iphb.c';f.write_text(old)
        subprocess.run(['patch','-s','-p1','-i',str(here/'whole-seconds.patch')],cwd=d,check=True)
        c=r'''
#include <sys/time.h>
#include <stdbool.h>
#include <stdio.h>
#include <limits.h>
#define dsme_log(...) ((void)0)
#define tv_lt(a,b) timercmp(a,b,<)
#define tv_gt(a,b) timercmp(a,b,>)
static const struct timeval tv_invalid={INT_MAX,0};
static int linux_alarm_timerfd;
'''
        for name,code in [('old_delay',part(old)),('new_delay',part(f.read_text()))]:
            c+=f'static long {name}(struct timeval wakeup,const struct timeval *now) {{long sleeptime=INT_MAX;\n'+code+'\nreturn sleeptime; }\n'
        c+=r'''
int main(void) {
  const int s[] = { -1,0,1,2,3,4,5,6,7,8,9,10,11,20,30,60,90,960,1799,1800,1801,3600,86400,86401 };
  long n=0,adjusted=0,nearly=0,disabled=0,unchanged=0;
  for(int fd=-1;fd<=0;fd++) for(unsigned int k=0;k<sizeof(s)/sizeof(s[0]);k++) {
    linux_alarm_timerfd=fd;
    for(int i=0;i<=100;i++) for(int j=0;j<=100;j++) {
      struct timeval a={100,i==100?999999:i*10000};
      struct timeval b={100+s[k],j==100?999999:j*10000};
      long delta=(b.tv_sec-a.tv_sec)*1000000L+b.tv_usec-a.tv_usec;
      long prior=old_delay(b,&a),value=new_delay(b,&a);
      long expected=(delta<=0)?INT_MAX:s[k];
      if(prior!=expected)return 2;
      if(delta>=3000000 && fd>=0)expected=delta/1000000;
      if(value!=expected||value>prior||value<prior-1)return 3;
      if(value!=prior)adjusted++;else unchanged++;
      if(delta<3000000)nearly++;
      if(fd<0){ if(value!=prior)return 4;disabled++; }
      n++;
    }
    struct timeval a={100,0};
    if(new_delay(tv_invalid,&a)!=INT_MAX)return 5;
  }
  printf("{\"inputs\":%ld,\"adjusted\":%ld,\"unchanged\":%ld,\"no_timerfd\":%ld,\"expired_or_near\":%ld}\n",n,adjusted,unchanged,disabled,nearly);
}
'''
        (d/'test.c').write_text(c)
        subprocess.run(['cc','-O2','-Wall','-Werror','test.c','-o','test'],cwd=d,check=True)
        r=json.loads(subprocess.check_output([d/'test'],text=True))
        check(r['inputs']==489648 and r['no_timerfd']==244824 and r['adjusted']+r['unchanged']==r['inputs'],'input count')
        print(json.dumps(r,sort_keys=True,indent=2))
if __name__=='__main__':
    SOURCE='e3c4d46886d26717244aeb2b2592315004051b54a1307a558de0579069cd550a'
    main(Path(sys.argv[1]))
