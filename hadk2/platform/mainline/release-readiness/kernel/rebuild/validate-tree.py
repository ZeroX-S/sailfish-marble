"""Check the builder kernel/modules against the live hardware coverage.

Usage: validate-tree.py TMPROOT current-boundaries.log module-summary.json
This checks binary compatibility and presence, not runtime behavior.
"""
import hashlib,json,subprocess,sys
from pathlib import Path
from elftools.elf.elffile import ELFFile
RELEASE="7.2.8-marble-hadk1"
VERSIONS={
    "snd_soc_aw88261":"r56.aw88263s5-uls", "snd_soc_sc8280xp":"r56.media-start2",
    "q6apm_dai":"r56.7.lifecycle2", "snd_q6apm":"r56.tdm-line1",
    "q6prm_clocks":"r56.v9-bclk2", "q6apm_lpass_dais":"r56.v9-tdm1",
}
def require(ok,msg):
    if not ok:raise SystemExit('blocked: '+str(msg))
def module(name):
    n=Path(name).name
    require(n.endswith('.ko'),name)
    return n[:-3].replace('-','_')
def index(base):
    mods={}
    for file in sorted(base.rglob('*.ko')):
        with file.open('rb') as f:
            elf=ELFFile(f)
            require(elf.header.e_machine=='EM_AARCH64',file)
            meta=elf.get_section_by_name('.modinfo')
            require(meta,file)
            fields=dict(row.split('=',1) for row in meta.data().decode('ascii',errors='replace').split('\0') if '=' in row)
            name=fields.get('name')
            require(name==module(file) and name not in mods,(file,name))
            vermagic=fields['vermagic'].split()
            require(vermagic[0]==RELEASE and 'modversions' in vermagic,(file,vermagic))
            versions=elf.get_section_by_name('__versions')
            require(versions and versions.data_size>0,file)
            if name in VERSIONS:
                require(fields.get('version')==VERSIONS[name],(name,fields.get('version')))
        mods[name]={'path':str(file.relative_to(base)),'sha256':hashlib.sha256(file.read_bytes()).hexdigest()}
    return mods
def main():
    root=Path(sys.argv[1])
    base=root/'lib/modules'/RELEASE
    old=json.loads(Path(sys.argv[3]).read_text())
    payloads=[row.split('|')[1] for row in Path(sys.argv[2]).read_text().splitlines() if row.startswith('payload|')]
    targets={r['module'] for r in old['modules']}
    require(len(targets)==138 and len(payloads)==96,'baseline mismatch')
    require((base/'modules.dep').is_file(),'missing depmod')
    builtins={module(n) for n in (base/'modules.builtin').read_text().splitlines() if n}
    mods=index(base)
    require(len(mods)>1300,'module count too low')
    require(set(VERSIONS)<=mods.keys(),'audio set incomplete')
    require('overlay' in builtins and 'overlay' not in mods,'expected built-in overlay')
    require('dummy' not in mods,'unexpected dummy')
    missing=targets-builtins-mods.keys()
    unmatched={path for path in payloads if module(path) not in mods}
    require(not missing,sorted(missing))
    require(not unmatched,sorted(unmatched))
    required={'msm_kgsl','goodix_fp','dm_snapshot','dm_bufio','dm_verity','marble_nci','marble_wlan_state',
        'marble_btpower','marble_snd_card_state','marble_focus_overlay','ov64b40','s5k3p9sp04','qcom_camss',
        'phy_qcom_mipi_csi2','qcom_iris','dw9768','snd_soc_lpass_tx_macro'}
    require(required<=mods.keys(),required-mods.keys())
    for n in required|set(VERSIONS):
        subprocess.run(['modprobe','-d',str(root),'-S',RELEASE,'--show-depends',n],
                       check=True,stdout=subprocess.DEVNULL)
    out=dict(release=RELEASE,module_count=len(mods),covered=len(targets),builtins_for_live=sorted(targets&builtins),
             payloads=len(payloads),by_name=mods,device_tested=False)
    (root/'coverage.json').write_text(json.dumps(out,indent=2,sort_keys=True)+'\n')
    print(f'abi_gate=pass|modules={len(mods)}|hardware_names={len(targets)}|builtins={sorted(targets&builtins)}|paths={len(payloads)}|boot_tested=0')
if __name__=='__main__':main()
