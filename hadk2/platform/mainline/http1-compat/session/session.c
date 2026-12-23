/* ARM64 network regression. Anonymous bytes only, no media I/O or saved profiles.
 * The caller creates an isolated DNS domain and two disposable network namespaces.
 */
#include <libsoup/soup.h>
#include <stdio.h>
#include <unistd.h>
#include <string.h>
#include <ifaddrs.h>

#define BYTES (8u * 1024u * 1024u)
#define BLOCK 65536
static unsigned served;

static void respond(SoupServer *server, SoupServerMessage *m, const char *path,
                    GHashTable *args, gpointer user)
{
    const char *want = served ? "/stream3" : "/stream1";
    const char *host = g_uri_get_host(soup_server_message_get_uri(m));
    g_autofree char *bytes = NULL;
    gsize size = 0;
    if (served >= 2 || strcmp(path, want) || g_strcmp0(host, "proof.marble.test") ||
        g_strcmp0(soup_server_message_get_method(m), "GET") ||
        soup_server_message_get_http_version(m) != SOUP_HTTP_1_1 ||
        !g_file_get_contents("/run/anonymous.bin", &bytes, &size, NULL) || size != BYTES) {
        soup_server_message_set_status(m, SOUP_STATUS_BAD_REQUEST, NULL);
        return;
    }
    soup_server_message_set_status(m, SOUP_STATUS_OK, NULL);
    soup_server_message_set_response(m, "application/octet-stream", SOUP_MEMORY_TAKE,
                                     g_steal_pointer(&bytes), size);
    /* Require a fresh DNS and TCP connection for the next request in this session. */
    soup_message_headers_replace(soup_server_message_get_response_headers(m), "Connection", "close");
    printf("server_get=%u|version=1.1|size=%zu\n", served*2+1, size);
    served++;
}
static int serve(void)
{
    g_autoptr(GInetAddress) ip = g_inet_address_new_from_string("198.18.45.1");
    g_autoptr(GSocketAddress) addr = g_inet_socket_address_new(ip, 8082);
    g_autoptr(SoupServer) server = soup_server_new(NULL, NULL);
    g_autoptr(GMainLoop) loop = g_main_loop_new(NULL, FALSE);
    soup_server_add_handler(server, NULL, respond, NULL, NULL);
    if (!soup_server_listen(server, addr, 0, NULL)) return 20;
    puts("endpoint=private|port=8082");
    g_main_loop_run(loop);
    return 0;
}
static int request(SoupSession *session, unsigned number)
{
    g_autofree char *url = g_strdup_printf("http://proof.marble.test:8082/stream%u", number);
    g_autoptr(SoupMessage) msg = soup_message_new("GET", url);
    g_autoptr(GError) error = NULL;
    gint64 start = g_get_monotonic_time();
    g_autoptr(GInputStream) in = soup_session_send(session, msg, NULL, &error);
    if (number%2 == 0) {
        if (in || !g_error_matches(error,G_RESOLVER_ERROR,G_RESOLVER_ERROR_NOT_FOUND)) {
            printf("unexpected_result=%u|code=%d\n", number, error ? error->code : -1);
            return 41;
        }
        printf("withdrawn_get=%u|reason=unresolved|pid=%d\n", number, getpid());
        return 0;
    }
    if (!in || soup_message_get_status(msg)!=200 || soup_message_get_http_version(msg)!=SOUP_HTTP_1_1)
        return 42;
    g_autoptr(GChecksum) digest = g_checksum_new(G_CHECKSUM_SHA256);
    guint8 buf[BLOCK];
    gsize count = 0, size = 0;
    while (size < BYTES) {
        if (!g_input_stream_read_all(in, buf, sizeof(buf), &count, NULL, &error) ||
            count != BLOCK) return 43;
        g_checksum_update(digest,buf,count);
        size += count;
        if (size == 6*1024*1024) printf("crossing=%u|bytes=%zu\n", number, size);
        g_usleep(30000);
    }
    if (g_input_stream_read(in,buf,1,NULL,&error)!=0 || !g_input_stream_close(in,NULL,&error))
        return 44;
    g_autofree char *hex = g_strdup(g_checksum_get_string(digest));
    printf("stream_get=%u|pid=%d|http=1.1|status=200|bytes=%zu|ms=%"G_GINT64_FORMAT"|sha=%s\n",
           number, getpid(), size, (g_get_monotonic_time()-start)/1000, hex);
    return 0;
}

int main(int argc, char **argv)
{
    if (getuid()!=100000 || geteuid()!=100000 || argc!=2) return 2;
    if (g_strcmp0(g_getenv("SOUP_FORCE_HTTP1"),"1")) return 3;
    struct ifaddrs *all = NULL;
    if (getifaddrs(&all)!=0) return 4;
    for (struct ifaddrs *p=all;p;p=p->ifa_next)
        if (strcmp(p->ifa_name,"lo") && strcmp(p->ifa_name,"ethtrial") &&
            strcmp(p->ifa_name,"underlay") && strcmp(p->ifa_name,"peerwg")) return 5;
    freeifaddrs(all);
    setbuf(stdout,NULL);
    alarm(51);
    if (!strcmp(argv[1],"serve")) return serve();
    if (strcmp(argv[1],"fetch")) return 6;
    g_autoptr(SoupSession) session = soup_session_new();
    soup_session_set_timeout(session,5);
    printf("app_session=%d|uid=%d|http1_env=1|library=%u.%u.%u\n",getpid(),getuid(),
           soup_get_major_version(),soup_get_minor_version(),soup_get_micro_version());
    for (unsigned i=1;i<=4;i++) {
        g_autofree char *step = g_strdup_printf("/run/request-%u",i);
        while (access(step,F_OK)) g_usleep(50000);
        int rc=request(session,i);
        if (rc) { printf("app_failure=%d|step=%u\n",rc,i);return rc; }
    }
    puts("session_complete=1|transfers=2|negative=2");
    return 0;
}
