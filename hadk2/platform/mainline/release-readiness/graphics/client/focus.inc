/* Exercise two private keyboard focus cycles. A non-changing framebuffer
 * cannot satisfy the test: each return needs a fresh typed digit and erase. */
static unsigned stage_no,cover_frames,cover_pixels,cover_opaque,cover_fractional;
static uint8_t cover_copy[456*730];
static unsigned long long start_ticks;
static uint32_t marker;
static unsigned long long read_ticks(void) {
    char path[80],text[2048];
    CHECK(snprintf(path,sizeof path,"/proc/%d/stat",app)>0);
    FILE *f=fopen(path,"re");CHECK(f);
    CHECK(fgets(text,sizeof text,f));fclose(f);
    char *p=strrchr(text,')');CHECK(p);
    char *tail=NULL;char *token=strtok_r(p+1," ",&tail);
    for(int n=3;n<22;n++) {CHECK(token);token=strtok_r(NULL," ",&tail);}
    CHECK(token);
    return strtoull(token,NULL,10);
}
static void observe_cover(struct wl_shm_buffer *b,int stride,uint32_t format) {
    CHECK(format==WL_SHM_FORMAT_ARGB8888 || format==WL_SHM_FORMAT_XRGB8888);
    wl_shm_buffer_begin_access(b);
    const uint8_t *data=wl_shm_buffer_get_data(b);CHECK(data);
    unsigned pixels=0,opaque=0,fractional=0;
    for(int y=0;y<730;y++)for(int x=0;x<456;x++){
        const uint8_t *p=data+(size_t)y*stride+4*x;
        uint8_t v=(uint8_t)((p[0]+2*p[1]+p[2]+2)/4);
        unsigned a=format==WL_SHM_FORMAT_ARGB8888?p[3]:255;
        cover_copy[y*456+x]=v;
        if(v>190)pixels++;
        if(a==255)opaque++;
        else if(a)fractional++;
    }
    wl_shm_buffer_end_access(b);
    cover_pixels=pixels;cover_opaque=opaque;cover_fractional=fractional;
    ++cover_frames;
}
static void save_cover(unsigned n) {
    if(!cover_frames){printf("cover=%u|absent=1\n",n);return;}
    char name[80];CHECK(snprintf(name,sizeof name,"/run/test/cover-%u.pgm",n)>0);
    FILE *f=fopen(name,"wx");CHECK(f);
    fputs("P5\n456 730\n255\n",f);
    CHECK(fwrite(cover_copy,1,sizeof cover_copy,f)==sizeof cover_copy && !fclose(f));
    printf("cover=%u|frames=%u|bright=%u|opaque=%u|fractional=%u\n",
           n,cover_frames,cover_pixels,cover_opaque,cover_fractional);
}
static void focus(bool in) {
    if(in){
        struct wl_array keys;wl_array_init(&keys);
        wl_keyboard_send_enter(keyboard,wl_display_next_serial(server),primary,&keys);
        wl_keyboard_send_modifiers(keyboard,wl_display_next_serial(server),0,0,0,0);
        wl_array_release(&keys);
    }else wl_keyboard_send_leave(keyboard,wl_display_next_serial(server),primary);
    entered=in;
    wl_display_flush_clients(server);
    printf("focus=%d|time_ms=%u|pid=%d|ticks=%llu|frames=%d|cover=%u\n",in,tick_ms(),(int)app,read_ticks(),frames,cover_frames);
}
static int next(unsigned ms) {
    ++stage_no;
    CHECK(!wl_event_source_timer_update(timer,ms));
    return 0;
}
static int advance(void *opaque) {
    (void)opaque;
    if(!primary || !keyboard || !frames){
        if(++timeout_count>=16){
            wl_display_terminate(server);return 0;
        }
        CHECK(!wl_event_source_timer_update(timer,250));return 0;
    }
    unsigned long long t=read_ticks();
    if(!stage_no)start_ticks=t;
    CHECK(t>0 && t==start_ticks);
    switch(stage_no) {
    case 0: focus(true);return next(850);
    case 1: key(2);steps++;return next(550);
    case 2: key(78);steps++;return next(550);
    case 3: key(test_case?4:3);steps++;return next(550);
    case 4: key(28);steps++;return next(1300);
    case 5: snapshot(0);save_cover(0);focus(false);return next(700);
    case 6: save_cover(1);focus(true);return next(400);
    case 7: marker=(unsigned)frames;key(6);steps++;return next(600);
    case 8: CHECK((unsigned)frames>marker);snapshot(1);marker=(unsigned)frames;key(14);steps++;return next(650);
    case 9: CHECK((unsigned)frames>marker);snapshot(2);save_cover(2);focus(false);return next(700);
    case 10: save_cover(3);focus(true);return next(400);
    case 11: marker=(unsigned)frames;key(7);steps++;return next(600);
    case 12: CHECK((unsigned)frames>marker);snapshot(3);marker=(unsigned)frames;key(14);steps++;return next(650);
    case 13:
        CHECK((unsigned)frames>marker);snapshot(4);save_cover(4);
        printf("focus_path=complete|cycles=2|pid=%d|ticks=%llu|map=%u|cover_frames=%u\n",
               (int)app,t,mapped(),cover_frames);
        closed=true;wl_display_terminate(server);return 0;
    default:abort();
    }
}
