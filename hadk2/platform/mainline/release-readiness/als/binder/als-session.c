// SPDX-License-Identifier: MIT
// One normal, unprivileged SensorFW ALS client. No direct HAL access.
#define _GNU_SOURCE
#include <gio/gio.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define BUS "com.nokia.SensorService"
#define MANAGER "/SensorManager"
#define SENSOR "alssensor"
static GDBusConnection *bus;
static gint session = -1;
static volatile sig_atomic_t stopped;
static void finish(int sig) { (void)sig; stopped = 1; }

static GVariant *request(gboolean manager, const char *method, GVariant *args,
                         const char *type)
{
    g_autoptr(GError) error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(bus, BUS,
        manager ? MANAGER : MANAGER "/" SENSOR, manager ? "local.SensorManager" : "local.ALSSensor",
        method, args, G_VARIANT_TYPE(type), G_DBUS_CALL_FLAGS_NO_AUTO_START, 1200, NULL, &error);
    if (!reply) fprintf(stderr,"failure=%s|code=%d\n",method,error ? error->code : -1);
    return reply;
}
static gboolean accepted(gboolean manager, const char *method, GVariant *args)
{
    g_autoptr(GVariant) reply = request(manager, method, args, "(b)");
    gboolean ok = FALSE;
    if (reply) g_variant_get(reply, "(b)", &ok);
    return ok;
}
static gboolean set_policy(gboolean flag)
{
    return accepted(FALSE,"setStandbyOverride",g_variant_new("(ib)",session,flag));
}
static gboolean action(const char *method)
{
    g_autoptr(GVariant) reply = request(FALSE,method,g_variant_new("(i)",session),"()");
    return reply != NULL;
}
static gboolean cache(unsigned index)
{
    g_autoptr(GVariant) reply = request(FALSE,"lux",NULL,"((tu))");
    if (!reply) return FALSE;
    guint64 time;
    guint value;
    g_variant_get(reply, "((tu))", &time,&value);
    printf("cache=%u|t=%"G_GUINT64_FORMAT"|lux=%u\n",index,time,value);
    return TRUE;
}
static gboolean consume(int fd)
{
    unsigned frames=0;
    for (unsigned i=0; i<6 && !stopped; ++i) {
        gint64 until=g_get_monotonic_time()+460000;
        while (!stopped) {
            gint64 left=until-g_get_monotonic_time();
            if (left<=0) break;
            struct pollfd p={.fd=fd,.events=POLLIN};
            int rc=poll(&p,1,(left+999)/1000);
            if (!rc) break;
            if (rc<0 || p.revents!=POLLIN) return FALSE;
            uint32_t count=0;
            if (recv(fd,&count,sizeof count,MSG_WAITALL)!=sizeof count || count!=1) return FALSE;
            struct { uint64_t time; uint32_t value; uint32_t padding; } sample;
            if (recv(fd,&sample,sizeof sample,MSG_WAITALL)!=sizeof sample || ++frames>32) return FALSE;
            printf("frame=%u|t=%"G_GUINT64_FORMAT"|lux=%u\n",frames,(guint64)sample.time,sample.value);
        }
        if (!cache(i+1)) return FALSE;
    }
    printf("frames=%u\n",frames);
    return !stopped;
}
int main(int argc, char **argv)
{
    if (argc!=2 || (strcmp(argv[1],"normal") && strcmp(argv[1],"standby")) ||
        getuid()!=100000 || geteuid()!=100000) return 2;
    setvbuf(stdout,NULL,_IOLBF,0);
    signal(SIGINT,finish);
    signal(SIGTERM,finish);
    signal(SIGHUP,finish);
    const gboolean override=!strcmp(argv[1],"standby");
    bus=g_bus_get_sync(G_BUS_TYPE_SYSTEM,NULL,NULL);
    if (!bus || !accepted(FALSE,"isValid",NULL)) return 3;
    gint64 pid=getpid();
    g_autoptr(GVariant) ticket=request(TRUE,"requestSensor",g_variant_new("(sx)",SENSOR,pid),"(i)");
    if (!ticket) return 4;
    g_variant_get(ticket,"(i)",&session);
    if (session<0) return 5;
    int fd=socket(AF_UNIX,SOCK_STREAM|SOCK_CLOEXEC,0);
    struct sockaddr_un addr={.sun_family=AF_UNIX,.sun_path="/run/sensord.sock"};
    struct timeval timeout={.tv_sec=1,.tv_usec=0};
    int result=6;
    gboolean started=FALSE, requested=FALSE, released=FALSE;
    char tag=0;
    if (fd<0 || setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof timeout) ||
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof timeout) ||
        connect(fd,(struct sockaddr*)&addr,sizeof addr) ||
        send(fd,&session,sizeof session,MSG_NOSIGNAL)!=sizeof session ||
        recv(fd,&tag,1,0)!=1 || tag!='\n') goto cleanup;
    printf("client=als|uid=%d|mode=%s|connected=1|time=%"G_GINT64_FORMAT"\n",getuid(),argv[1],g_get_monotonic_time());
    if (stopped || !cache(0)) goto cleanup;
    if (override) {
        requested=TRUE;
        if (!set_policy(TRUE)) goto cleanup;
    }
    started=TRUE;
    if (!action("start")) goto cleanup;
    printf("subscribed=1|override=%d\n",override);
    if (consume(fd)) result=0;
cleanup:
    if (requested && !set_policy(FALSE)) result=7;
    if (started && !action("stop")) result=8;
    released=accepted(TRUE,"releaseSensor",g_variant_new("(six)",SENSOR,session,pid));
    if (!released) result=9;
    if (fd>=0) close(fd);
    g_object_unref(bus);
    printf("client_end=%d|released=%d|time=%"G_GINT64_FORMAT"\n",result,released,g_get_monotonic_time());
    return result;
}
