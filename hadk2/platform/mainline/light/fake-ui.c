// SPDX-License-Identifier: MIT
// Only allowed inside the device-free test filesystem and isolated bus.
#include <gio/gio.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/vfs.h>
#include <linux/magic.h>
#define LCD "/sys/class/backlight/ae94000.dsi.0/"
#define BUS "unix:path=/run/dbus/system_bus_socket"
#define SERVICE "org.nemomobile.compositor"
static int in_view(void)
{
    struct statfs fs;
    return getpid()>1 && getpid()<10000 &&
        !statfs(LCD,&fs) && fs.f_type==TMPFS_MAGIC &&
        !access("/run/mbl-mce-emulation",R_OK) &&
        access("/dev/input/event2",F_OK) && access("/dev/snd",F_OK) &&
        access("/sys/power",F_OK) && access("/run/display",F_OK) &&
        !g_strcmp0(g_getenv("DBUS_SYSTEM_BUS_ADDRESS"),BUS);
}
#ifdef MODULE
#include "mce.h"
static guint source;
static gboolean step(gpointer unused)
{
    static int tick;
    (void)unused;
    ++tick;
    if(tick==2)datapipe_exec_full(&system_state_pipe,GINT_TO_POINTER(MCE_SYSTEM_STATE_USER));
    if(tick==5 || tick==15 || tick==25){
        datapipe_exec_full(&display_state_request_pipe,GINT_TO_POINTER(MCE_DISPLAY_OFF));
    }else if(tick==10 || tick==20){
        datapipe_exec_full(&display_state_request_pipe,GINT_TO_POINTER(MCE_DISPLAY_ON));
    }
    if(tick%5==4)fprintf(stderr,"virtual_tick=%d|state=%d|target=%d\n",tick,
        datapipe_get_gint(display_state_curr_pipe),datapipe_get_gint(display_state_next_pipe));
    if(tick>=29){source=0;return G_SOURCE_REMOVE;}
    return G_SOURCE_CONTINUE;
}
G_MODULE_EXPORT const gchar *g_module_check_init(GModule *m)
{
    (void)m;
    if(!in_view())return "wrong test environment";
    source=g_timeout_add(220,step,NULL);
    return NULL;
}
G_MODULE_EXPORT void g_module_unload(GModule *m)
{
    (void)m;
    if(source)g_source_remove(source);
    source=0;
}
#else
static int getnum(const char *p)
{
    FILE *f=fopen(p,"re");int v=-1;
    if(!f || fscanf(f,"%d",&v)!=1)exit(11);
    fclose(f);return v;
}
static void serve(GDBusConnection *conn,const gchar *sender,const gchar *path,const gchar *iface,
                  const gchar *method,GVariant *args,GDBusMethodInvocation *req,gpointer unused)
{
    (void)conn;(void)sender;(void)path;(void)iface;(void)unused;
    if(!strcmp(method,"privateGetSetupActions")){
        g_dbus_method_invocation_return_value(req,g_variant_new("(u)",0U));return;
    }
    if(strcmp(method,"setUpdatesEnabled"))exit(12);
    gboolean on=0;
    g_variant_get(args,"(b)",&on);
    int previous=getnum(LCD"bl_power");
    int level=getnum(LCD"brightness");
    if(on)g_usleep(235000);
    int held=getnum(LCD"brightness");
    FILE *f=fopen(LCD"bl_power","w");
    if(!f || fprintf(f,"%d\n",on?0:4)<0 || fclose(f))exit(13);
    printf("ack=%d|old_power=%d|entry=%d|before_ack=%d|new_power=%d\n",on,previous,level,held,getnum(LCD"bl_power"));
    g_dbus_method_invocation_return_value(req,NULL);
}
int main(void)
{
    if(!in_view())return 2;
    setvbuf(stdout,NULL,_IOLBF,0);
    const char xml[]="<node><interface name='"SERVICE"'>"
        "<method name='privateGetSetupActions'><arg type='u' direction='out'/></method>"
        "<method name='setUpdatesEnabled'><arg type='b' direction='in'/></method></interface></node>";
    GDBusConnection *c=g_bus_get_sync(G_BUS_TYPE_SYSTEM,NULL,NULL);
    GDBusNodeInfo *i=g_dbus_node_info_new_for_xml(xml,NULL);
    static const GDBusInterfaceVTable table={.method_call=serve};
    if(!c || !i || !g_dbus_connection_register_object(c,"/",i->interfaces[0],&table,NULL,NULL,NULL))return 3;
    const char *roles[]={SERVICE,"org.nemomobile.lipstick"};
    for(unsigned j=0;j<G_N_ELEMENTS(roles);j++){
        GVariant *r=g_dbus_connection_call_sync(c,"org.freedesktop.DBus","/org/freedesktop/DBus",
           "org.freedesktop.DBus","RequestName",g_variant_new("(su)",roles[j],4u),
           G_VARIANT_TYPE("(u)"),G_DBUS_CALL_FLAGS_NO_AUTO_START,1000,NULL,NULL);
        guint32 code=0;
        if(!r)return 4;
        g_variant_get(r,"(u)",&code);g_variant_unref(r);
        if(code!=1)return 5;
    }
    puts("fake_ui=ready");
    g_main_loop_run(g_main_loop_new(NULL,FALSE));
    return 0;
}
#endif
