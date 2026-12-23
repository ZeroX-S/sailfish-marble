/* SPDX-License-Identifier: GPL-2.0-only */
#define main feedback_candidate_main
#include "boot-feedback.c"
#undef main

int main(int argc,char **argv)
{
    const char *address=getenv("DBUS_SYSTEM_BUS_ADDRESS");
    if(argc!=3||!address||strncmp(address,"unix:path=/tmp/marble-boot-readiness-ipc.",41))return 2;
    char *end=NULL;double seconds=strtod(argv[1],&end);
    if(!end||*end||seconds<0.1||seconds>3||(strcmp(argv[2],"ready")&&strcmp(argv[2],"unavailable")))return 2;
    struct bus_api bus;if(!bus_load(&bus))return 2;
    char owner[256]="";unsigned attempts=0;const char *reason=NULL;
    double start=boottime(),deadline=start+seconds;
    bool ready=initial_display_wait(&bus,deadline,owner,sizeof owner,&attempts,&reason);
    double elapsed=boottime()-start;
    initial_pause_cancel(&bus,owner);bus_release(&bus);
    printf("ipc_readiness=%s|attempts=%u|owner=%s|elapsed=%.6f|reason=%s\n",ready?"ready":"unavailable",attempts,owner,elapsed,reason);
    return (ready==!strcmp(argv[2],"ready")&&elapsed<=seconds+0.15)?0:1;
}
