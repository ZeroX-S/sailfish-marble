// SPDX-License-Identifier: GPL-2.0-only
// Two isolated versions of the resolver's callbacks. Only GLib collection
// management is real. No bus operations or sockets are implemented here.
#include <assert.h>
#include <glib.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#define DBG(...) ((void)0)
static unsigned int critical, disabled, enabled, updates;
static unsigned int update_interfaces_source;
static GHashTable *interface_hash;
#include "data.inc"
static gboolean update_systemd_resolved(gpointer data) {
    (void)data;
    ++updates;
    update_interfaces_source=0;
    return G_SOURCE_REMOVE;
}
static void resolved_disable_interface(int index) {assert(index>0);disabled++;}
static void set_systemd_resolved_values(struct dns_interface *i) {assert(i);enabled++;}
static void update_interface_dns_and_domain(struct dns_interface *i) {
    i->needs_domain_update=true;
    i->needs_server_update=true;
}
#include "prior.inc"
#include "candidate.inc"
static void count_critical(const gchar *domain,GLogLevelFlags flags,const gchar *message,gpointer arg) {
    (void)domain;(void)flags;(void)arg;
    assert(strstr(message,"g_hash_table_foreach")&&strstr(message,"version"));
    ++critical;
}
static void seed(int n,bool full) {
    struct dns_interface *i=g_new0(struct dns_interface,1);
    i->index=n;
    i->enabled=true;
    if(full) {
        i->servers=g_list_append(NULL,g_strdup("198.18.45.1"));
        i->domains=g_list_append(NULL,g_strdup("marble.test"));
    }
    g_hash_table_insert(interface_hash,GINT_TO_POINTER(n),i);
}
static unsigned remaining(void) {return g_hash_table_size(interface_hash);}
static void drain(void) {
    while(g_main_context_iteration(NULL,FALSE));
    assert(!update_interfaces_source);
}
int main(void) {
    unsigned control=0,step=0,diff=0;
    guint handler=g_log_set_handler("GLib",G_LOG_LEVEL_CRITICAL,count_critical,NULL);
    interface_hash=g_hash_table_new_full(g_direct_hash,compare_index,NULL,free_dns_interface);
    for (unsigned i=0;i<24;i++) {
        for(int j=1;j<=4;j++)seed(j,true);
        struct interface_search_data data={.index4=1,.index6=2,.vpn_index=3,.disconnected=true};
        prior_walk(&data);
        if(remaining()!=1)++diff;
        g_hash_table_remove_all(interface_hash);
        drain();control++;
    }
    assert(control==24&&diff==24&&critical==24);
    printf("baseline=%u|assertions=%u|incomplete=%u\n",control,critical,diff);
    critical=updates=0;
    for (unsigned v=0;v<64;v++) {
        for (int count=3;count<=9;count++) {
            int first=1+(int)(v%count),other=1+first%count;
            for (int j=1;j<=count;j++)seed(j,true);
            disabled=enabled=0;
            struct interface_search_data data={.index4=first,.index6=other,
                 .vpn_index=first,.disconnected=true};
            unsigned old=updates;
            candidate_walk(&data);drain();
            assert(!critical && remaining()==(unsigned)count-2 && disabled==2 && updates==old+1);
            for(int j=1;j<=count;j++){
                struct dns_interface *item=g_hash_table_lookup(interface_hash,GINT_TO_POINTER(j));
                if(j==first||j==other)assert(item==NULL);
                else assert(item&&item->enabled&&item->servers&&item->domains);
            }
            seed(first,false);
            seed(other,false);
            data=(struct interface_search_data){.forced=true};
            candidate_walk(&data);drain();
            assert(remaining()==(unsigned)count-2 && disabled==(unsigned)count+2);
            data=(struct interface_search_data){.forced=true,.enable=true};
            candidate_walk(&data);drain();
            assert(remaining()==(unsigned)count-2 && enabled==(unsigned)count-2);
            data=(struct interface_search_data){.forced=true,.disconnected=true};
            candidate_walk(&data);drain();
            assert(!remaining() && !critical);
            ++step;
        }
    }
    assert(step==448&&updates==1792);
    printf("fixed=%u|passes=%u|assertions=%u|left=%u\n",step,updates,critical,remaining());
    g_hash_table_destroy(interface_hash);
    g_log_remove_handler("GLib",handler);
    return 0;
}
