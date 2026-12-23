/* Only in the isolated process namespace and private socketpair.
 * The application, input focus and frame memory all belong to this test.
 * There is no wl_display_connect, evdev/uinput, network or host bus. */
#include <sys/mman.h>
#include <sys/stat.h>
#include <xkbcommon/xkbcommon.h>
#include <signal.h>
#include <errno.h>
static pid_t app;
static struct wl_resource *keyboard,*primary;
static struct wl_event_source *timer;
static unsigned map_bytes,steps,transitions,last_snapshot,timeout_count;
static int test_case;
static bool entered,closed;
static uint8_t *gray;
static int width,height;
static uint32_t tick_ms(void) {
    struct timespec now;
    CHECK(clock_gettime(CLOCK_MONOTONIC,&now)==0);
    return (uint32_t)((uint64_t)now.tv_sec*1000+now.tv_nsec/1000000);
}
static void get_keyboard(struct wl_client *c,struct wl_resource *seat,uint32_t id){
    (void)seat;
    CHECK(!keyboard);
    keyboard=wl_resource_create(c,&wl_keyboard_interface,1,id);
    CHECK(keyboard);
    wl_resource_set_implementation(keyboard,NULL,NULL,NULL);
    struct xkb_context *ctx=xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    CHECK(ctx);
    const struct xkb_rule_names names={.rules="evdev",.model="pc105",.layout="us"};
    struct xkb_keymap *km=xkb_keymap_new_from_names(ctx,&names,XKB_KEYMAP_COMPILE_NO_FLAGS);
    CHECK(km);
    char *text=xkb_keymap_get_as_string(km,XKB_KEYMAP_FORMAT_TEXT_V1);
    CHECK(text);
    map_bytes=strlen(text)+1;
    CHECK(map_bytes<200000);
    int fd=memfd_create("marble-private-keyboard",MFD_CLOEXEC);
    CHECK(fd!=-1 && write(fd,text,map_bytes)==(int)map_bytes);
    CHECK(lseek(fd,0,SEEK_SET)==0);
    wl_keyboard_send_keymap(keyboard,WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1,fd,map_bytes);
    close(fd);free(text);xkb_keymap_unref(km);xkb_context_unref(ctx);
    puts("private_keyboard=ready|layout=us|scope=socketpair");
}
static const struct wl_seat_interface seat_ops={.get_keyboard=get_keyboard};
static void bind_seat(struct wl_client *c,void *data,uint32_t ver,uint32_t id){
    (void)data;
    struct wl_resource *seat=wl_resource_create(c,&wl_seat_interface,ver,id);
    CHECK(seat);
    wl_resource_set_implementation(seat,&seat_ops,NULL,NULL);
    wl_seat_send_capabilities(seat,WL_SEAT_CAPABILITY_KEYBOARD);
}
static void key(unsigned code){
    CHECK(entered && primary && keyboard);
    wl_keyboard_send_key(keyboard,wl_display_next_serial(server),tick_ms(),code,WL_KEYBOARD_KEY_STATE_PRESSED);
    wl_keyboard_send_key(keyboard,wl_display_next_serial(server),tick_ms()+1,code,WL_KEYBOARD_KEY_STATE_RELEASED);
    wl_display_flush_clients(server);
    printf("private_key=%u|step=%u|frames_before=%d\n",code,steps,frames);
}
static unsigned mapped(void) {
    char path[80],line[1024];unsigned mask=0;
    CHECK(snprintf(path,sizeof path,"/proc/%d/maps",app)>0);
    FILE *f=fopen(path,"re");CHECK(f);
    while(fgets(line,sizeof line,f)){
        if(!strstr(line,"r-xp"))continue;
        if(strstr(line,"/usr/bin/jolla-calculator"))mask|=1;
        if(strstr(line,"libsailfishcalculatorplugin.so"))mask|=2;
        if(strstr(line,"/marble-turnip/lib/libvulkan_freedreno.so"))mask|=4;
        if(strstr(line,"/marble-turnip/lib/libEGL.so.1"))mask|=8;
        if(strstr(line,"/marble-turnip/lib/libGLESv2.so.2"))mask|=16;
        if(strstr(line,"/marble-turnip/lib/libgallium-26.1.0.so"))mask|=32;
        if(strstr(line,"/libEGL_adreno.so")||strstr(line,"/libGLESv2_adreno.so"))mask|=64;
    }
    fclose(f);return mask;
}
static void snapshot(unsigned n){
    CHECK(gray && width>0 && height>0 && primary);
    char name[80];CHECK(snprintf(name,sizeof name,"/run/test/%u.pgm",n)>0);
    FILE *f=fopen(name,"wx");CHECK(f);
    fprintf(f,"P5\n%d %d\n255\n",width,height);
    CHECK(fwrite(gray,1,(size_t)width*height,f)==(size_t)width*height);
    CHECK(!fclose(f));
    printf("sample=%u|frame=%d|size=%dx%d|mapped=%u|pid=%d\n",n,frames,width,height,mapped(),(int)app);
    if(n && last_snapshot!=(unsigned)frames)transitions++;
    last_snapshot=frames;
}
static int advance(void *opaque){
    (void)opaque;
    /* Physical keyboard events are never injected. 2,3,4,5 denote row
     * digits 1..4, 78 is keypad plus, 28 is Return in the private US map. */
    static const unsigned serials[][5]={{2,78,3,28,0},{2,78,4,28,0},{4,28,0,0,0},{5,28,0,0,0}};
    if(!primary || !keyboard || !frames){
        if(++timeout_count>=19){
            printf("app_pending=1|frames=%d|keyboard=%d|primary=%d\n",frames,!!keyboard,!!primary);
            wl_display_terminate(server);return 0;
        }
        CHECK(!wl_event_source_timer_update(timer,250));return 0;
    }
    if(!entered){
        struct wl_array keys;
        wl_array_init(&keys);
        wl_keyboard_send_enter(keyboard,wl_display_next_serial(server),primary,&keys);
        wl_keyboard_send_modifiers(keyboard,wl_display_next_serial(server),0,0,0,0);
        wl_display_flush_clients(server);
        wl_array_release(&keys);
        entered=true;
        CHECK(!wl_event_source_timer_update(timer,850));return 0;
    }
    snapshot(steps);
    unsigned k=serials[test_case][steps];
    if(k){
        key(k);steps++;
        CHECK(!wl_event_source_timer_update(timer,k==28?1000:620));
    }else{
        closed=true;
        wl_display_terminate(server);
    }
    return 0;
}
static void receive(struct wl_resource *surface,struct wl_resource *r) {
    struct wl_shm_buffer *b=wl_shm_buffer_get(r);
    CHECK(b);
    int w=wl_shm_buffer_get_width(b),h=wl_shm_buffer_get_height(b),stride=wl_shm_buffer_get_stride(b);
    uint32_t format=wl_shm_buffer_get_format(b);
    CHECK(w>0&&h>0&&w<=2160&&h<=3000&&stride>=w*4&&stride<=w*4+8192);
    CHECK(format==WL_SHM_FORMAT_XRGB8888||format==WL_SHM_FORMAT_ARGB8888);
    if(w==1080 && h==2400){
        if(!primary){
            primary=surface;width=w;height=h;
            gray=malloc((size_t)w*h);CHECK(gray);
            printf("first=private|size=%dx%d|stride=%d|format=%u\n",w,h,stride,format);
        }
        if(primary==surface) {
            wl_shm_buffer_begin_access(b);
            const uint8_t *pixels=wl_shm_buffer_get_data(b);CHECK(pixels);
            for(int y=0;y<h;y++){
                const uint8_t *p=pixels+(size_t)y*stride;
                uint8_t *dst=gray+(size_t)y*w;
                for(int x=0;x<w;x++,p+=4)dst[x]=(uint8_t)((p[0]+p[1]*2+p[2]+2)/4);
            }
            wl_shm_buffer_end_access(b);
            frames++;
        }
    }else if(releases<4) printf("aux_frame=%dx%d\n",w,h);
    wl_buffer_send_release(r);releases++;
}
static void calculator(int fd) {
    char arg[32];
    CHECK(snprintf(arg,sizeof arg,"%d",fd)>0);
    CHECK(!fcntl(fd,F_SETFD,0) && !setenv("WAYLAND_SOCKET",arg,1));
    CHECK(!setenv("QT_QPA_PLATFORM","wayland",1) && !setenv("QT_WAYLAND_DISABLE_WINDOWDECORATION","1",1));
    CHECK(!setenv("QT_WAYLAND_CLIENT_BUFFER_INTEGRATION","wayland-egl",1) && !setenv("QSG_RENDER_LOOP","basic",1));
    CHECK(!setenv("QT_QPA_FONTDIR","/usr/share/fonts",1));
    execl("/usr/bin/jolla-calculator","jolla-calculator",(char*)NULL);
    fatal("calculator exec",__LINE__);
}
static int run_calculator(int argc,char **argv) {
    struct rlimit lim={0,0};
    CHECK(argc==2 && strlen(argv[1])==1 && argv[1][0]>='0' && argv[1][0]<='3');
    test_case=argv[1][0]-'0';
    CHECK(getuid()==100000 && geteuid()==100000 && !setrlimit(RLIMIT_CORE,&lim));
    CHECK(!getenv("WAYLAND_DISPLAY") && !getenv("WAYLAND_SOCKET") && !getenv("DISPLAY"));
    CHECK(access("/run/display",F_OK)!=0 && access("/dev/input",F_OK)!=0 && access("/dev/uinput",F_OK)!=0);
    CHECK(access("/dev/snd",F_OK)!=0 && access("/home/defaultuser",F_OK)!=0 && access("/dev/block",F_OK)!=0);
    CHECK(!access("/run/data-free-test",R_OK) && !strcmp(getenv("HOME"),"/run/private"));
    int sockets[2];
    CHECK(socketpair(AF_UNIX,SOCK_STREAM|SOCK_CLOEXEC,0,sockets)==0);
    setbuf(stdout,NULL);
    alarm(14);
    app=fork();CHECK(app>=0);
    if(!app){close(sockets[0]);calculator(sockets[1]);return 99;}
    close(sockets[1]);
    server=wl_display_create();CHECK(server && !wl_display_init_shm(server));
    CHECK(wl_global_create(server,&wl_compositor_interface,3,NULL,bind_core));
    CHECK(wl_global_create(server,&wl_output_interface,2,NULL,bind_output));
    CHECK(wl_global_create(server,&wl_shell_interface,1,NULL,bind_shell));
    CHECK(wl_global_create(server,&wl_seat_interface,1,NULL,bind_seat));
    struct wl_client *c=wl_client_create(server,sockets[0]);CHECK(c);
    struct wl_listener end={.notify=disconnected};
    wl_client_add_destroy_listener(c,&end);
    timer=wl_event_loop_add_timer(wl_display_get_event_loop(server),advance,NULL);CHECK(timer);
    CHECK(!wl_event_source_timer_update(timer,600));
    wl_display_run(server);
    int status=0;int waited=waitpid(app,&status,WNOHANG);
    if(!waited){
        CHECK(!kill(app,SIGTERM));
        CHECK(waitpid(app,&status,0)==app);
    }
    printf("child=%d|signal=%d|exit=%d|finished=%d\n",(int)app,WIFSIGNALED(status)?WTERMSIG(status):0,
           WIFEXITED(status)?WEXITSTATUS(status):-1,closed);
    printf("roles=transient:%u|fullscreen:%u\n",transients,fullscreen_count);
    wl_event_source_remove(timer);
    wl_display_destroy_clients(server);
    wl_display_destroy(server);free(gray);
    printf("calc_trial=%d|frames=%d|releases=%d|callbacks=%d|steps=%u|changed_steps=%u|damage=%u|damage_buffer=%u|bound=%d\n",
           test_case,frames,releases,callbacks,steps,transitions,damage_requests,damage_buffer_requests,bound_version);
    return closed && frames>=3 && !damage_buffer_requests ? 0:42;
}
