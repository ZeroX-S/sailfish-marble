/* Parser tests. No kernel journal, files, device nodes or services. */
#include <assert.h>
#ifdef NDEBUG
#error Assertions required
#endif
static int record(struct stats *s,const char *text) {
    char b[2048];
    size_t size=strlen(text);
    assert(size<sizeof b);
    memcpy(b,text,size+1);
    return parse(s,b,size);
}
int main(void) {
    const char *invalid[]={"", "6,1,40,-;partial","-1,1,1,-;x\n","6,,2,-;x\n","6,2,3,;x\n",
        "6,2,-3,-;x\n","192,2,3,-;x\n","6,2,0,-\n ;dict\n","6,2,3,-\n",
        "7,18446744073709551615,0,-;a\n","7,18446744073709551616,0,-;a\n","5,0,18446744073709551616,-;x\n"};
    struct stats s={0};
    for(size_t i=0;i<sizeof invalid/sizeof *invalid;i++)assert(record(&s,invalid[i])<0);
    assert(!s.records);
    char hidden[]="1,0,0,-;x\0hi\n";
    assert(parse(&s,hidden,sizeof(hidden)-1)<0);
    assert(!record(&s,"6,0,0,-;Linux version 7.2.8\n"));
    assert(!record(&s,"6,1,42,-,caller=T1;Machine model: Marble based on Qualcomm Technologies, Inc SM7475\n"));
    assert(!record(&s,"14,2,43,-;Linux version 7.2.8 user\n"));
    assert(!record(&s,"14,3,44,-;Machine model: Marble based on Qualcomm Technologies, Inc SM7475\n"));
    assert(!record(&s,"4,4,45,-;omit-this-secret\n SUBSYSTEM=kgsl AHB\n"));
    assert(!record(&s,"2,5,46,-;Kernel panic\n"));
    assert(!record(&s,"3,6,48,-;kgsl Runtime PM usage count underflow AHB\n"));
    assert(!record(&s,"3,7,48,c;qcom ADC no channels\n"));
    assert(!record(&s,"3,8,50,-;watchdog timeout\n"));
    assert(!record(&s,"3,9,51,-;qcom-iris: vpu20_4v.mbn failed\n"));
    assert(!record(&s,"11,10,52,-;marble_test=blocked\n"));
    assert(!record(&s,"3,12,51,-;end\n"));
    assert(record(&s,"6,12,53,-;duplicate\n")<0 && record(&s,"6,11,54,-;rewind\n")<0);
    assert(s.version==1 && s.board==1 && s.kernel==9 && s.records==12 && s.first==0 && s.last==12);
    assert(s.panic==1 && s.ahb==1 && s.pm==1 && s.adc==1 && s.watchdog==1 && s.firmware==1 && s.blocked==1);
    assert(s.high==6 && s.severe==1 && s.missing==1 && s.backwards==1);
    char out[768];
    const char *id="11111111-1111-4111-8111-111111111111";
    assert(format(out,sizeof out,&s,id,"begin",0,55)>0 && !strstr(out,"omit-this-secret"));
    assert(format(out,sizeof out,&s,"wrong","begin",0,55)<0);
    assert(format(out,6,&s,id,"begin",0,55)<0);
    assert(format(out,sizeof out,&s,id,"begin",99,55)<0);
    s.records=LIMIT;
    assert(record(&s,"3,13,53,-;excess\n")<0);
    puts("parser=passed|bad_text=12|embedded_nul=1|valid=12|user_spoof_ignored=2|sensitive_text=0|gap=1|backwards=1");
    return 0;
}
