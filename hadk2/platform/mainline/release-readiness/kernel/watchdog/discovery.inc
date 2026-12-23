/* Exercise the exact old/new SCM functions with memory-only backends.
 * The sole interface to a "firmware" UID is an in-memory 16-byte comparison.
 */
typedef struct { unsigned int a; unsigned short b,c; unsigned char d[8]; } uuid_t;
#define UUID_INIT(a,b,c,...) {a,b,c,{__VA_ARGS__}}
static const uuid_t offered[] = {
    UUID_INIT(0,0,0,0,0,0,0,0,0,0,0),
    UUID_INIT(0xc1d58fcd,0xa453,0x5fdb,0x92,0x65,0xce,0x36,0x67,0x3d,0x5f,0x14),
    UUID_INIT(0xbd54bd19,0x1b57,0x370b,0x9b,0x60,0x6f,0x94,0xe6,0x9d,0x53,0x54),
    UUID_INIT(0xbd54bd19,0x1b57,0x370b,0x9b,0x60,0x6f,0x94,0xe6,0x9d,0x53,0x55)
};
static int feature,conduit,provider,registration,queries,check_dt,created,held;
struct device { void *data; };
struct qcom_scm { struct device *dev; const char *wdt_uid,*wdt_route; int wdt_error; };
struct platform_device { struct device dev; };
static struct platform_device simulated;
struct device_node { int status; };
static struct device_node candidates[2];
static void *dev_get_drvdata(struct device *dev) {return dev->data;}
#define ARRAY_SIZE(a) ((int)(sizeof(a)/sizeof(a[0])))
#define IS_ENABLED(k) (feature)
#define IS_ERR(p) ((p) == NULL)
#define PTR_ERR(p) (-ENOMEM)
#define SMCCC_CONDUIT_NONE 0
#define dev_err(dev,...) ((void)(dev))
#define dev_warn(dev,...) ((void)(dev))
#define sysfs_emit(buf,...) snprintf((buf),128,__VA_ARGS__)
struct attribute { int ro; };
struct device_attribute { struct attribute attr; };
struct attribute_group { const char *name; struct attribute **attrs; };
#define DEVICE_ATTR_RO(key) struct device_attribute dev_attr_##key = { { 1 } }
static int arm_smccc_1_1_get_conduit(void) {return conduit;}
static int arm_smccc_hypervisor_has_uuid(const uuid_t *p) {
    assert(sizeof(*p)==16);
    ++queries;
    assert(queries<=2 && !memcmp(p,&offered[queries],sizeof(*p)));
    return conduit && !memcmp(p,&offered[provider],sizeof(*p));
}
static struct device_node *of_find_compatible_node(void *root,void *type,const char *name) {
    assert(!root && !type && check_dt<2);
    assert(!strcmp(name, check_dt?"arm,sbsa-gwdt":"qcom,kpss-wdt"));
    struct device_node *node=&candidates[check_dt++];
    return node->status ? node : NULL;
}
static int of_device_is_available(struct device_node *n){return n && n->status==2;}
static void of_node_put(struct device_node *n){(void)n;}
static struct platform_device *platform_device_register_simple(const char *key,int n,void *r,int nr) {
    assert(!strcmp(key,"gunyah-wdt") && n==-1 && !r && !nr);
    assert(created++==0);
    return registration==1 ? NULL:&simulated;
}
static void qcom_scm_gunyah_wdt_free(void *unused){assert(unused==&simulated);}
static int devm_add_action_or_reset(struct device *dev,void (*action)(void *),void *p) {
    assert(dev && action==qcom_scm_gunyah_wdt_free && p==&simulated);
    if(registration==2){action(p);return -EIO;}
    held++;return 0;
}
#include "scm-old.inc"
#include "scm-new.inc"
static void routes(void) {
    int runs=0,base_count=0,after_count=0,unsupported=0,errors=0,reads=0;
    assert(!strcmp(qcom_scm_wdt_group.name,"watchdog_discovery"));
    for(int i=0;i<3;i++)assert(qcom_scm_wdt_group.attrs[i]->ro);
    assert(!qcom_scm_wdt_group.attrs[3]);
    for(feature=0;feature<=1;feature++)
    for(conduit=0;conduit<=2;conduit++)
    for(provider=0;provider<4;provider++)
    for(int a=0;a<3;a++)
    for(int b=0;b<3;b++)
    for(registration=0;registration<3;registration++){
        candidates[0].status=a; candidates[1].status=b;
        struct device dev={0};
        struct qcom_scm scm={.dev=&dev};
        dev.data=&scm;
        queries=check_dt=created=held=0;
        original_scm_probe(&scm);
        int match=feature && conduit && (provider==1 || provider==2);
        int should_create=match && a!=2 && b!=2;
        assert(queries==feature && created==(should_create && provider==1));
        assert(held==(created && !registration));
        base_count+=held;
        queries=check_dt=created=held=0;
        qcom_scm_gunyah_wdt_init(&scm);
        assert(queries==((!feature || !conduit)?0:provider==1?1:2));
        assert(check_dt==(match?(a==2?1:2):0));
        assert(created==should_create && held==(should_create && !registration));
        const char *source=!feature||!conduit?"not-queried":provider==1?"gunyah":provider==2?"qualcomm":"unmatched";
        const char *route=!feature?"discovery-unavailable":!conduit?"no-conduit":!match?"not-registered":
            a==2?"qcom,kpss-wdt":b==2?"arm,sbsa-gwdt":registration==1?"register-failed":
            registration==2?"registration-rolled-back":"platform-registered";
        int err=should_create && registration ? (registration==1?-ENOMEM:-EIO):0;
        assert(!strcmp(scm.wdt_uid,source) && !strcmp(scm.wdt_route,route) && scm.wdt_error==err);
        int saved=queries;
        char buf[128],expected[128];
        for(int round=0;round<2;round++) {
            snprintf(expected,sizeof expected,"%s\n",source);
            assert(wdt_uid_show(&dev,NULL,buf)>0 && !strcmp(buf,expected));
            snprintf(expected,sizeof expected,"%s\n",route);
            assert(wdt_route_show(&dev,NULL,buf)>0 && !strcmp(buf,expected));
            snprintf(expected,sizeof expected,"%d\n",err);
            assert(wdt_error_show(&dev,NULL,buf)>0 && !strcmp(buf,expected));
            assert(queries==saved);
            reads+=3;
        }
        if(!match)unsupported+=held;
        if(err)errors++;
        after_count+=held;runs++;
    }
    printf("discovery=%d|stock_kept=%d|updated_kept=%d|unmatched_kept=%d|reported_errors=%d|cached_reads=%d\n",
        runs,base_count,after_count,unsupported,errors,reads);
}
