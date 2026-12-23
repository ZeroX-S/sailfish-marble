#!/usr/bin/env python3
"""Adapt 7.2.8 from two verified files. No changes to the original source tree."""
from pathlib import Path
import difflib,hashlib,os,json,re,sys,subprocess,tempfile
here=Path(__file__).resolve().parent
SCM='drivers/firmware/qcom/qcom_scm.c'
WDT='drivers/watchdog/gunyah_wdt.c'
FILES={SCM:('original.c','3f3343e6b5ba4c71a62624e82f57cefd66029c27ac4ead9aaf34a5d602a68901'),
       WDT:('gunyah_wdt.c','c4163cb94142a13a12eac78037fbc26ea5c11cb60fead5773ed2c1b0dfd76589')}
PATCHES={SCM:'0001-marble-scm-watchdog-discovery.patch',WDT:'0002-marble-gunyah-watchdog-resume.patch'}
def need(ok,msg):
    if not ok:raise ValueError(msg)
def sha(blob):return hashlib.sha256(blob).hexdigest()
def verified(path,pin):
    b=path.read_bytes()
    need(sha(b)==pin and not path.is_symlink(),path)
    return b
def change(s,old,new):
    need(s.count(old)==1,old)
    return s.replace(old,new)
def source(d):
    ref=d.parent/'kernel-abi-20261218/watchdog'
    return {k:verified(ref/f,h).decode() for k,(f,h) in FILES.items()}

# Preserve the canonical UUID as the first check. The alternative value comes
# from Stanislav Aleksandrov's Qualcomm SCM change 13d0dc9cd5f7836e7a3c4f9a34fcf3e03c5823c3.
def discover(s):
    s=change(s,'#include <linux/types.h>','#include <linux/sysfs.h>\n#include <linux/types.h>')
    s=change(s,'\tunsigned int wq_cnt;\n};','''	unsigned int wq_cnt;

	/* Written only during probe. Reading these fields does not call firmware. */
	const char *wdt_uid;
	const char *wdt_route;
	int wdt_error;
};''')
    start='static void qcom_scm_gunyah_wdt_init(struct qcom_scm *scm)'
    s=change(s,start,r'''static ssize_t wdt_uid_show(struct device *dev,
			    struct device_attribute *attr, char *buf)
{
	struct qcom_scm *scm = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%s\n", scm->wdt_uid);
}
static DEVICE_ATTR_RO(wdt_uid);

static ssize_t wdt_route_show(struct device *dev,
			      struct device_attribute *attr, char *buf)
{
	struct qcom_scm *scm = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%s\n", scm->wdt_route);
}
static DEVICE_ATTR_RO(wdt_route);

static ssize_t wdt_error_show(struct device *dev,
			      struct device_attribute *attr, char *buf)
{
	struct qcom_scm *scm = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%d\n", scm->wdt_error);
}
static DEVICE_ATTR_RO(wdt_error);

static struct attribute *qcom_scm_wdt_attrs[] = {
	&dev_attr_wdt_uid.attr,
	&dev_attr_wdt_route.attr,
	&dev_attr_wdt_error.attr,
	NULL,
};

static const struct attribute_group qcom_scm_wdt_group = {
	.name = "watchdog_discovery",
	.attrs = qcom_scm_wdt_attrs,
};

'''+start)
    token='\tstatic const char * const of_wdt_compatible[] = {'
    s=change(s,token,'''	static const uuid_t qcom_uid =
		UUID_INIT(0xbd54bd19, 0x1b57, 0x370b, 0x9b, 0x60,
			  0x6f, 0x94, 0xe6, 0x9d, 0x53, 0x54);
'''+token)
    s=change(s,'''	/* Bail out if we are not running under Gunyah */
	if (!IS_ENABLED(CONFIG_HAVE_ARM_SMCCC_DISCOVERY) ||
	    !arm_smccc_hypervisor_has_uuid(&gunyah_uuid))
		return;''','''	scm->wdt_uid = "not-queried";
	scm->wdt_route = "discovery-unavailable";
	if (!IS_ENABLED(CONFIG_HAVE_ARM_SMCCC_DISCOVERY))
		return;
	if (arm_smccc_1_1_get_conduit() == SMCCC_CONDUIT_NONE) {
		scm->wdt_route = "no-conduit";
		return;
	}

	if (arm_smccc_hypervisor_has_uuid(&gunyah_uuid)) {
		scm->wdt_uid = "gunyah";
	} else if (arm_smccc_hypervisor_has_uuid(&qcom_uid)) {
		scm->wdt_uid = "qualcomm";
	} else {
		/* A negative match also covers a query that is unsupported. */
		scm->wdt_uid = "unmatched";
		scm->wdt_route = "not-registered";
		return;
	}''')
    s=change(s,'\t\tif (of_wdt_available)\n\t\t\treturn;','''		if (of_wdt_available) {
			scm->wdt_route = of_wdt_compatible[i];
			return;
		}''')
    s=change(s,'\tif (IS_ERR(gunyah_wdt_dev)) {','''	if (IS_ERR(gunyah_wdt_dev)) {
		scm->wdt_route = "register-failed";
		scm->wdt_error = PTR_ERR(gunyah_wdt_dev);''')
    s=change(s,'''	devm_add_action_or_reset(scm->dev, qcom_scm_gunyah_wdt_free,
				 gunyah_wdt_dev);''','''	scm->wdt_error = devm_add_action_or_reset(scm->dev,
						  qcom_scm_gunyah_wdt_free,
						  gunyah_wdt_dev);
	scm->wdt_route = scm->wdt_error ? "registration-rolled-back" :
					  "platform-registered";''')
    s=change(s,'\tqcom_scm_gunyah_wdt_init(scm);',r'''	qcom_scm_gunyah_wdt_init(scm);
	ret = devm_device_add_group(scm->dev, &qcom_scm_wdt_group);
	if (ret)
		dev_warn(scm->dev, "Watchdog discovery attributes unavailable: %d\n",
			 ret);''')
    return s
def resume(s):
    # Separate the already-disabled resume path from open/reprogram.
    # Also propagate a failed suspend or resume operation to the PM core.
    start='static int gunyah_wdt_start(struct watchdog_device *wdd)'
    s=change(s,start,start.replace('_start','_arm'))
    first=s.index('\tret = gunyah_wdt_call(GUNYAH_WDT_CONTROL, WDT_CTRL_DISABLE, 0);')
    last=s.index('\ttimeout_ms = wdd->timeout',first)
    disable=s[first:last]
    tail='static int gunyah_wdt_stop(struct watchdog_device *wdd)'
    s=change(s[:first]+s[last:],tail,start+'''
{
	struct device *dev = wdd->parent;
	int ret;

'''+disable+'''	return gunyah_wdt_arm(wdd);
}

'''+tail)
    s=change(s,'\tif (watchdog_active(wdd))\n\t\tgunyah_wdt_stop(wdd);\n\n\treturn 0;','\treturn watchdog_active(wdd) ? gunyah_wdt_stop(wdd) : 0;')
    s=change(s,'\tif (watchdog_active(wdd))\n\t\tgunyah_wdt_start(wdd);\n\n\treturn 0;','\treturn watchdog_active(wdd) ? gunyah_wdt_arm(wdd) : 0;')
    return s
def derive(d):
    before=source(d)
    after={SCM:discover(before[SCM]),WDT:resume(before[WDT])}
    diffs={k:''.join(difflib.unified_diff(before[k].splitlines(True),v.splitlines(True),'a/'+k,'b/'+k)) for k,v in after.items()}
    return before,after,diffs
def inspect(d):
    before,after,patches=derive(d)
    with tempfile.TemporaryDirectory(prefix='marble-watchdog-') as temp:
        for k,delta in patches.items():
            path=Path(temp)/k
            path.parent.mkdir(exist_ok=True,parents=True)
            path.write_text(before[k])
            actual=here/'candidate'/PATCHES[k]
            need(actual.read_text()==delta,k)
            for direction,expect in [('-N',after[k]),('-R',before[k])]:
                subprocess.run(['patch','-s','-f','-F','0','-p1',direction,'-i',str(actual)],cwd=temp,timeout=3,check=True)
                need(path.read_text()==expect,'patch mismatch')
    return {k:dict(input=sha(before[k].encode()),output=sha(after[k].encode()),patch=sha(patches[k].encode())) for k in patches}
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    if sys.argv[2:]==['--create']:
        out=here/'candidate';out.mkdir()
        for k,v in derive(d)[2].items():(out/PATCHES[k]).write_text(v)
    else:need(len(sys.argv)==2,'evidence dir')
    print(json.dumps(inspect(d),sort_keys=True,indent=2))
