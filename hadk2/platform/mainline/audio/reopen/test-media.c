int main(void)
{
    struct aw_prof_desc desc[]={{0},{1},{2}};
    for(unsigned index=0;index<6;++index) for(unsigned test=0;test<16;++test) {
        char *names[]={"Music","Receiver","Voice"};
        selected_profile=index;initial(index>=3,0);
        observed=read_error=0;
        other_machine=test==11;
        marble_top_legacy=test!=1;
        struct aw_device d={.channel=index>=3,.dev=index>=3?"0-0035":"0-0034",.regmap=&bus,.chip_id=0x2032,
            .prof_index=index%3,.prof_cur=index%3,.volume_desc={60,0,720},.prof_info={3,names,desc}};
        struct aw88261 a={.aw_pa=&d,.regmap=&bus,.keep_fw_i2s=true,.playback_active=true,.phase_sync=true,.generation=3};
        if(test==6)bus.words[1]=0;
        if(test==7)d.dev="0-0035";
        if(test==8)d.channel=1;
        if(test==9)names[0]="Other";
        if(test==10)a.keep_fw_i2s=false;
        if(test==12)profiles[index][11]^=0x1000;
        if(test==13){a.phase_sync=false;d.prof_cur=-1;}
        if(test==14)initial(index>=3,1);
        if(test==15)initial(index>=3,3);
        int rc;
        if(test==2) {
            a.playback_triggered=true;rc=aw88263s_start_locked(&a);
        } else rc=aw88263s_start_sync(&a);
        assert(!a.media_legacy_request && !a.lock);
        if(test==12)profiles[index][11]^=0x1000;
        unsigned split=bus.count;
        if(!rc) {
            assert(d.status==1);
            bus.words[2]=test==0?0x184:0;
            if(test==4 || test==5)read_error=test-3;
        }
        int stop=aw88263s_stop_sync(&a);
        assert(!a.lock && !d.status);
        assert(!rc || test==6 || test==14 || test==15);
        if(!rc && CANDIDATE) {
            assert(observed==1);
            assert(read_rc_seen==((test==4 || test==5)?-EIO:0));
            if(test==0)assert(flags_seen==0x184 && !next_seen);
        }
        assert(stop==((test==4 || test==5)?-EIO:0));
        output(index,test,rc,stop,split);
    }
}
