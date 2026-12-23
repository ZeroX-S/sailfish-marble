/* SPDX-License-Identifier: LGPL-2.1-only */
#define _GNU_SOURCE
#include "marble-memory.h"
#include <assert.h>

static int tested;
static bool parse(const char *s, bool psi)
{
    struct memory_reading r = {0};
    FILE *f = fmemopen((void*)s,strlen(s),"r");
    assert(f);
    bool ok = psi ? read_stalls(f,&r) : read_capacity(f,&r);
    fclose(f);
    ++tested;
    return ok;
}
#define N MEMNOTIFY_LEVEL_NORMAL
#define W MEMNOTIFY_LEVEL_WARNING
#define C MEMNOTIFY_LEVEL_CRITICAL
#define U MEMNOTIFY_LEVEL_UNKNOWN
static void policy(void)
{
    struct pressure_state s = {U,-1};
    struct memory_reading r = {1000000,810000,0,0,true};
#define check(a,b,c,t,expected) do { r.available_kib=a; r.some=b; r.full=c; \
    assert(decide(&s,&r,(t)*1000LL)==expected); ++tested; } while (0)
    check(810000,0,0,0,N);
    check(80001,0,0,25,N);
    check(80000,0,0,50,W);
    check(100000,0,0,100,W);
    check(100001,0,0,101,N);
    check(810000,1000,0,300,W);
    check(810000,500,0,310,W);
    check(810000,499,0,330,N);
    check(810000,800,700,340,W);
    check(810000,10000,10000,5040,W);
    check(810000,0,0,5100,N);
    check(50000,500,500,6000,W);
    check(50000,500,500,7999,W);
    check(50000,500,500,8000,C);
    check(51000,0,0,8090,W);
    check(120000,0,0,8100,N);
    check(0,0,0,9000,W);
    check(31000,0,0,10000,W);
    check(30000,0,0,11000,W);
    check(30000,0,0,12000,W);
    check(30000,0,0,13000,C);
    check(50000,0,0,14200,C);
    assert(decide(&s,NULL,17000000)==U); ++tested;
    check(30000,0,0,18111,W);
    check(210000,0,0,20111,N);
    r.psi=false;
    check(650000,10000,10000,22111,N);
    check(50000,10000,10000,24111,W);
    check(50000,10000,10000,26111,W);
}
int main(void)
{
    assert(parse("MemTotal: 100 kB\nMemAvailable: 0 kB\n",false));
    assert(!parse("MemFree: 1 kB\nMemTotal: 100 kB\n",false));
    assert(!parse("MemTotal: 100 kB\nMemAvailable: 101 kB\n",false));
    assert(!parse("MemTotal: 100 kB\nMemAvailable: -1 kB\n",false));
    assert(!parse("MemTotal: 100 kB\nMemAvailable: 1 MB\n",false));
    assert(!parse("MemTotal: 1 kB\nMemAvailable: 1 kB\nMemTotal: 1 kB\n",false));
    assert(!parse("MemTotal: 18446744073709551616 kB\nMemAvailable: 1 kB\n",false));
    assert(!parse("MemTotal: 18446744073709551615 kB\nMemAvailable: 1 kB\n",false));
    assert(!parse("MemTotal: 1 kB\nMemAvailable: 1 kB",false));
    assert(parse("some avg10=100.00 avg60=5.00\nfull avg10=0.12 avg60=0.00\n",true));
    assert(!parse("some avg10=0.20 avg60=5.00\nfull avg10=1.12 avg60=0.00\n",true));
    assert(!parse("some avg10=3.0 avg60=5.00\nfull avg10=0.00 avg60=0.00\n",true));
    assert(!parse("some avg10=100.01 avg60=5.00\nfull avg10=0.00 avg60=0.00\n",true));
    assert(!parse("some avg10=4.00 avg60=5.00\n",true));
    policy();
    printf("memory_unit_cases=%d\n",tested);
    return 0;
}
