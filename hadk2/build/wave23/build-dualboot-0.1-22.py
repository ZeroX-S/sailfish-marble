#!/usr/bin/env python3
"""Build adaptation-marble-hadk2-dualboot-0.1-22.aarch64.rpm with Wave A7 fixes:
1. Patched ipa.ko (wave23-0007):
   - Fix upstream drivers/net/ipa/ipa_table.c:ipa_filter_reset_table() SRAM corruption on
     modem SSR (pass dense filtered-endpoint index instead of raw endpoint_id; fixes post-SSR
     IPv6 RA loss / DataFailCause 2250 / VoLTE & VoNR IMS registration failure without reboot).
   - Call pm_wakeup_event(ipa->dev, 3000) on IPA_IRQ_TX_SUSPEND.
   - Synced in updates/ipa.ko, modem-ipa/ipa.ko, modem-ipa/ipa.sha256, modem-ipa/ipa-build-id.sha256.
2. Patched qcom_glink_smem.ko (wave23-0008):
   - Enable wakeup on modem GLINK edge only (label == "modem") and hold a bounded 4000 ms
     pm_wakeup_dev_event() on RX IRQ so autosleep does not re-freeze userspace 10us after
     ath11k cold-resume (prevents nr5g_rrc_misc.c:639 modem watchdogs during s2idle).
   - Installed via marble-overrides/qcom_glink_smem.ko + /etc/depmod.d/10-marble-overrides.conf,
     loaded with SHA-256 verification in phone-core-typec.sh, and synced in modem-ipa/ + ipa.sha256.
3. Enable smp2p-modem wakeup via /etc/udev/rules.d/96-marble-modem-wakeup.rules,
   configure-fastwake, and %post so modem crash notifications wake s2idle immediately.
4. Fixed modem-start post-SSR recovery (both supervise & legacy copies):
   - Fix broken awk escaping in ofono_bool_true / ofono_str_val (unit-tested at build time).
   - Faster remoteproc (0.5s) and rmnet_ipa0 (0.2s) polling.
   - Reconcile ofono Online state FIRST (waiting for Online=false transition & handling InProgress),
     then check org.ofono.IpMultimediaSystem Registration/Registered and only clear
     vendor.ims.modemssr + try-restart marble-official-ims.service if IMS did not auto-register.
"""
from pathlib import Path
import hashlib
import os
import shutil
import struct
import subprocess

REPO_ROOT = Path(__file__).resolve().parents[3]
W23 = Path(os.environ.get("MARBLE_W23_DIR", "work/wave23-full-hardening"))
TOOLS = Path(os.environ.get("MARBLE_TOOLS_DIR", REPO_ROOT / "hadk2/platform/tools"))

DEPMOD_OVERRIDE = """# Prefer Marble adaptation override modules over stock kernel/ and updates/ modules
override msm_kgsl 7.2.8-marble-hadk2 marble-overrides
override qcom_glink_smem 7.2.8-marble-hadk2 marble-overrides
"""

UDEV_MODEM_WAKEUP = """# Wave A7: keep smp2p-modem wakeup enabled so modem SSR/crash events wake s2idle immediately
ACTION=="add|change", SUBSYSTEM=="platform", KERNEL=="smp2p-modem", ATTR{power/wakeup}="enabled"
"""

OLD_TYPEC_INSMOD = '''    [ ! -d "/sys/module/$name" ] || continue
    "$bb" timeout -k 2 12 "$bb" insmod "$modules/$module" || fail "module-$name"'''

NEW_TYPEC_INSMOD_TMPL = '''    [ ! -d "/sys/module/$name" ] || continue
    image="$modules/$module"
    if [ "$module" = qcom_glink_smem.ko ]; then
        # Wave A7: load verified patched qcom_glink_smem.ko (modem GLINK s2idle wakeup hold).
        image=/lib/modules/7.2.8-marble-hadk2/marble-overrides/qcom_glink_smem.ko
        expected_sha=__GLINK_SHA__
        [ -f "$image" ] || fail "missing-hadk2-override-$name"
        actual_sha=$("$bb" sha256sum "$image")
        actual_sha=${actual_sha%% *}
        [ "$actual_sha" = "$expected_sha" ] || fail "digest-mismatch-$name"
    fi
    "$bb" timeout -k 2 12 "$bb" insmod "$image" || fail "module-$name"'''

OLD_FASTWAKE_HEAD = """[ "$(uname -r)" = 7.2.8-marble-hadk2 ] || exit 0
printf '%s\\n' s2idle > /sys/power/mem_sleep"""

NEW_FASTWAKE_HEAD = """[ "$(uname -r)" = 7.2.8-marble-hadk2 ] || exit 0
printf '%s\\n' s2idle > /sys/power/mem_sleep
if [ -w /sys/bus/platform/devices/smp2p-modem/power/wakeup ]; then
    printf '%s\\n' enabled > /sys/bus/platform/devices/smp2p-modem/power/wakeup || true
fi"""

NEW_SSR_BLOCK = r'''ssr_wakelock_held=0
acquire_ssr_wakelock() {
    if [ -w /sys/power/wake_lock ] && printf 'marble-modem-ssr\n' > /sys/power/wake_lock 2>/dev/null; then
        ssr_wakelock_held=1
    fi
}
release_ssr_wakelock() {
    if [ "${ssr_wakelock_held:-0}" = 1 ] && [ -w /sys/power/wake_unlock ]; then
        printf 'marble-modem-ssr\n' > /sys/power/wake_unlock 2>/dev/null || :
    fi
    ssr_wakelock_held=0
}

ofono_prop() {
    "$bb" timeout -k 1 5 dbus-send --system --print-reply --dest=org.ofono "$1" "$2" 2>/dev/null || :
}

ofono_bool_true() {
    printf '%s\n' "$1" | awk -v key="$2" '
        found {
            if (/boolean true/) { ok=1; exit }
            ok=0; exit
        }
        index($0, "string \"" key "\"") { found=1 }
        END { exit !ok }'
}

ofono_str_val() {
    printf '%s\n' "$1" | awk -v key="$2" '
        found {
            if (/string "/) {
                sub(/^.*string "/, ""); sub(/".*$/, ""); print
            }
            exit
        }
        index($0, "string \"" key "\"") { found=1 }'
}

reconcile_ofono_post_ssr() {
    # After kernel SSR, qcrilNrd can settle in Radio Off(0)/LPM while ofono still
    # believes Online=true and stays stuck in Status=searching forever.
    # Only cycle modems that are Powered=true, Online=true, and SIM Present=true
    # (never override Airplane/Flight Mode where Online=false).
    command -v dbus-send >/dev/null 2>&1 || return 0
    systemctl is-active --quiet ofono.service || return 0
    for m in /ril_0 /ril_1; do
        mprops=$(ofono_prop "$m" org.ofono.Modem.GetProperties)
        [ -n "$mprops" ] || continue
        ofono_bool_true "$mprops" Powered || continue
        ofono_bool_true "$mprops" Online || continue
        sprops=$(ofono_prop "$m" org.ofono.SimManager.GetProperties)
        ofono_bool_true "$sprops" Present || continue
        nprops=$(ofono_prop "$m" org.ofono.NetworkRegistration.GetProperties)
        nst=$(ofono_str_val "$nprops" Status)
        if [ "$nst" = registered ] || [ "$nst" = roaming ]; then
            printf 'marble_halium_modem_ssr_ofono=ok|modem=%s|status=%s\n' "$m" "$nst" >&2
            continue
        fi
        printf 'marble_halium_modem_ssr_ofono=reonline|modem=%s|prev_status=%s\n' "$m" "${nst:-none}" >&2
        "$bb" timeout -k 1 10 dbus-send --system --print-reply --dest=org.ofono "$m" \
            org.ofono.Modem.SetProperty string:"Online" variant:boolean:false >/dev/null 2>&1 || :
        # Wait up to 8s for Online=false transition (or early auto-registration).
        for _ in 1 2 3 4 5 6 7 8; do
            sleep 1
            mprops=$(ofono_prop "$m" org.ofono.Modem.GetProperties)
            if ! ofono_bool_true "$mprops" Online; then
                break
            fi
            nprops=$(ofono_prop "$m" org.ofono.NetworkRegistration.GetProperties)
            nst=$(ofono_str_val "$nprops" Status)
            if [ "$nst" = registered ] || [ "$nst" = roaming ]; then
                break
            fi
        done
        # Bring Online back to true (tolerating InProgress / Sailfish auto-reonline).
        for _ in 1 2 3 4 5; do
            mprops=$(ofono_prop "$m" org.ofono.Modem.GetProperties)
            if ofono_bool_true "$mprops" Online; then
                break
            fi
            "$bb" timeout -k 1 10 dbus-send --system --print-reply --dest=org.ofono "$m" \
                org.ofono.Modem.SetProperty string:"Online" variant:boolean:true >/dev/null 2>&1 || :
            sleep 2
        done
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            nprops=$(ofono_prop "$m" org.ofono.NetworkRegistration.GetProperties)
            nst=$(ofono_str_val "$nprops" Status)
            if [ "$nst" = registered ] || [ "$nst" = roaming ]; then
                break
            fi
            sleep 2
        done
        printf 'marble_halium_modem_ssr_ofono=done|modem=%s|status=%s\n' "$m" "${nst:-none}" >&2
    done
}

reconcile_ims_post_ssr() {
    # Only intervene after ofono registration if VoLTE/VoNR IMS is enabled (auto)
    # on a registered SIM slot and fails to self-register within 6s.
    systemctl is-active --quiet marble-official-ims.service || return 0
    command -v dbus-send >/dev/null 2>&1 || return 0
    systemctl is-active --quiet ofono.service || return 0
    need_restart=0
    for _ in 1 2 3; do
        need_restart=0
        for m in /ril_0 /ril_1; do
            mprops=$(ofono_prop "$m" org.ofono.Modem.GetProperties)
            [ -n "$mprops" ] || continue
            ofono_bool_true "$mprops" Powered || continue
            ofono_bool_true "$mprops" Online || continue
            sprops=$(ofono_prop "$m" org.ofono.SimManager.GetProperties)
            ofono_bool_true "$sprops" Present || continue
            nprops=$(ofono_prop "$m" org.ofono.NetworkRegistration.GetProperties)
            nst=$(ofono_str_val "$nprops" Status)
            if [ "$nst" != registered ] && [ "$nst" != roaming ]; then
                continue
            fi
            iprops=$(ofono_prop "$m" org.ofono.IpMultimediaSystem.GetProperties)
            [ -n "$iprops" ] || continue
            imode=$(ofono_str_val "$iprops" Registration)
            if [ "$imode" = disabled ] || [ "$imode" = off ] || [ -z "$imode" ]; then
                continue
            fi
            if ! ofono_bool_true "$iprops" Registered; then
                need_restart=1
            fi
        done
        [ "$need_restart" = 1 ] || break
        sleep 2
    done
    if [ "$need_restart" = 1 ]; then
        android /system/bin/setprop vendor.ims.modemssr 0 >/dev/null 2>&1 || :
        "$bb" timeout -k 2 20 systemctl try-restart marble-official-ims.service >/dev/null 2>&1 || :
        printf 'marble_halium_modem_ssr_ims=restarted\n' >&2
    else
        printf 'marble_halium_modem_ssr_ims=ok\n' >&2
    fi
}

wait_modem_ssr_recovery() {
    # Keep rmtfs, oem_tftp, and firmware_class.path alive across kernel remoteproc SSR
    # so modem.b* segments remain accessible instead of racing cleanup() -> -ENOENT.
    mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
    [ "$mstate" != running ] || return 0
    acquire_ssr_wakelock
    printf 'marble_halium_modem_ssr=waiting|state=%s|boot_id=%s\n' "$mstate" "$boot" >&2
    recovered=0
    for _ in $(seq 1 60); do
        if ! check_modem_helpers; then
            release_ssr_wakelock
            return 1
        fi
        sleep 0.5
        mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
        if [ "$mstate" = running ]; then
            recovered=1
            break
        fi
    done
    if [ "$recovered" != 1 ]; then
        printf 'marble_halium_modem_ssr=timeout|state=%s|boot_id=%s\n' "$mstate" "$boot" >&2
        release_ssr_wakelock
        return 1
    fi
    printf 'marble_halium_modem_ssr=recovered|boot_id=%s\n' "$boot" >&2
    # ipa_modem_start() recreates rmnet_ipa0 administratively DOWN after SSR;
    # bring it back UP promptly before IMS/ofono resume.
    for _ in $(seq 1 50); do
        [ ! -e /sys/class/net/rmnet_ipa0/ifindex ] || break
        sleep 0.2
    done
    if [ -e /sys/class/net/rmnet_ipa0/ifindex ] && ip link set dev rmnet_ipa0 up 2>/dev/null; then
        printf 'marble_halium_modem_ssr_ipa=up|interface=rmnet_ipa0\n' >&2
    else
        printf 'marble_halium_modem_ssr_ipa=warn|interface=rmnet_ipa0\n' >&2
    fi
    # Hold CPU awake briefly so qcrilNrd/netmgrd finish QMI/PDC post-SSR re-init,
    # reconcile ofono FIRST, then verify/refresh IMS only if it did not self-register.
    sleep 4
    reconcile_ofono_post_ssr || :
    reconcile_ims_post_ssr || :
    release_ssr_wakelock
    return 0
}'''


def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def verify_module_export_kabi(exporter_ko: Path, consumer_ko: Path):
    """Verify every symbol exported by exporter_ko that consumer_ko imports has an exact CRC match."""
    def parse_ko(ko: Path):
        data = ko.read_bytes()
        e_shoff = struct.unpack_from("<Q", data, 40)[0]
        e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
        def sh(i):
            return struct.unpack_from("<IIQQQQIIQQ", data, e_shoff + i * e_shentsize)
        shstr = sh(e_shstrndx)
        strtab = data[shstr[4]:shstr[4] + shstr[5]]
        secs = []
        for i in range(e_shnum):
            s = sh(i)
            name = strtab[s[0]:].split(b"\x00", 1)[0].decode()
            secs.append((name, data[s[4]:s[4] + s[5]]))
        by_name = dict(secs)
        exports = {}
        symdata, symstr = by_name[".symtab"], by_name[".strtab"]
        for i in range(0, len(symdata), 24):
            st_name, _, _, st_shndx, st_value, _ = struct.unpack_from("<IBBHQQ", symdata, i)
            sname = symstr[st_name:].split(b"\x00", 1)[0].decode()
            if sname.startswith("__crc_"):
                _, sec_bytes = secs[st_shndx]
                exports[sname[len("__crc_"):]] = struct.unpack_from("<I", sec_bytes, st_value)[0]
        imports = {}
        if "__versions" in by_name:
            v = by_name["__versions"]
            for i in range(0, len(v), 64):
                crc = struct.unpack_from("<Q", v, i)[0] & 0xffffffff
                sym = v[i + 8:i + 64].split(b"\x00", 1)[0].decode()
                imports[sym] = crc
        return exports, imports

    exports, _ = parse_ko(exporter_ko)
    _, imports = parse_ko(consumer_ko)
    checked = 0
    for sym, exp_crc in exports.items():
        if sym in imports:
            assert imports[sym] == exp_crc, (
                f"KABI CRC mismatch for {sym}: {exporter_ko.name} exports {exp_crc:#x} "
                f"but {consumer_ko.name} imports {imports[sym]:#x}"
            )
            checked += 1
    assert checked > 0, f"Expected shared symbols between {exporter_ko.name} and {consumer_ko.name}"
    print(f"KABI_EXPORT_CHECK=PASS exporter={exporter_ko.name} consumer={consumer_ko.name} matched={checked}")


def unit_test_ofono_parsers(modem_start_path: Path):
    """Extract ofono_bool_true & ofono_str_val from generated modem-start and test on real dbus-send output."""
    txt = modem_start_path.read_text()
    start = txt.index("ofono_bool_true() {")
    end = txt.index("reconcile_ofono_post_ssr() {")
    fns = txt[start:end]
    test_script = f"""set -eu
{fns}
SAMPLE_MODEM='method return time=1 sender=:1.32 -> destination=:1.947 serial=1 reply_serial=2
   array [
      dict entry(
         string "Online"
         variant             boolean true
      )
      dict entry(
         string "Powered"
         variant             boolean true
      )
      dict entry(
         string "Lockdown"
         variant             boolean false
      )
      dict entry(
         string "Interfaces"
         variant             array [
            string "org.ofono.NetworkRegistration"
         ]
      )
   ]'
SAMPLE_NET='method return time=1 sender=:1.32 -> destination=:1.947 serial=2 reply_serial=2
   array [
      dict entry(
         string "Status"
         variant             string "registered"
      )
      dict entry(
         string "Technology"
         variant             string "nr"
      )
   ]'
SAMPLE_IMS='method return time=1 sender=:1.32 -> destination=:1.947 serial=3 reply_serial=2
   array [
      dict entry(
         string "Registered"
         variant             boolean false
      )
      dict entry(
         string "Registration"
         variant             string "auto"
      )
      dict entry(
         string "VoiceCapable"
         variant             boolean false
      )
   ]'
ofono_bool_true "$SAMPLE_MODEM" Online
ofono_bool_true "$SAMPLE_MODEM" Powered
! ofono_bool_true "$SAMPLE_MODEM" Lockdown
! ofono_bool_true "$SAMPLE_MODEM" Interfaces
! ofono_bool_true "$SAMPLE_MODEM" MissingKey
! ofono_bool_true "$SAMPLE_IMS" Registered
[ "$(ofono_str_val "$SAMPLE_NET" Status)" = "registered" ]
[ "$(ofono_str_val "$SAMPLE_NET" Technology)" = "nr" ]
[ "$(ofono_str_val "$SAMPLE_IMS" Registration)" = "auto" ]
[ -z "$(ofono_str_val "$SAMPLE_MODEM" Interfaces)" ]
[ -z "$(ofono_str_val "$SAMPLE_MODEM" MissingKey)" ]
echo "OFONO_PARSER_UNIT_TEST=PASS"
"""
    res = subprocess.run(["sh", "-c", test_script], check=True, capture_output=True, text=True)
    assert "OFONO_PARSER_UNIT_TEST=PASS" in res.stdout, res.stdout


def main():
    src21 = W23 / "rpmbuild-dualboot-21"
    dst22 = W23 / "rpmbuild-dualboot-22"
    if dst22.exists():
        shutil.rmtree(dst22)
    shutil.copytree(src21, dst22, symlinks=True)

    payload = dst22 / "SOURCES/payload"

    # 1. Read verified stripped Wave A7 modules and ipa-meta.txt
    ipa_ko = W23 / "modules/ipa.ko"
    glink_ko = W23 / "modules/qcom_glink_smem.ko"
    ipa_meta = W23 / "modules/ipa-meta.txt"
    assert ipa_ko.is_file() and glink_ko.is_file() and ipa_meta.is_file()

    meta_lines = [l.strip() for l in ipa_meta.read_text().splitlines() if l.strip()]
    assert len(meta_lines) == 2
    ipa_sha = sha256(ipa_ko)
    assert ipa_sha == meta_lines[0], f"ipa.ko sha mismatch: {ipa_sha} vs {meta_lines[0]}"
    ipa_note_sha = meta_lines[1]
    glink_sha = sha256(glink_ko)

    # Sanity check modules are stripped (not multi-MB DWARF blobs)
    assert ipa_ko.stat().st_size < 1_000_000, f"ipa.ko looks unstripped: {ipa_ko.stat().st_size}"
    assert glink_ko.stat().st_size < 100_000, f"qcom_glink_smem.ko looks unstripped: {glink_ko.stat().st_size}"
    # Verify qcom_glink_smem.ko exported symbol CRCs match qcom_common.ko imports
    verify_module_export_kabi(glink_ko, payload / "usr/share/marble-hadk2-dual/modem-ipa/qcom_common.ko")

    # 2. Install ipa.ko in updates/ and modem-ipa/, update ipa-build-id.sha256 & ipa.sha256
    for dst in (
        payload / "lib/modules/7.2.8-marble-hadk2/updates/ipa.ko",
        payload / "usr/share/marble-hadk2-dual/modem-ipa/ipa.ko",
    ):
        assert dst.is_file()
        shutil.copy2(ipa_ko, dst)
        os.chmod(dst, 0o644)

    build_id_file = payload / "usr/share/marble-hadk2-dual/modem-ipa/ipa-build-id.sha256"
    build_id_file.write_text(f"{ipa_note_sha}  /sys/module/ipa/notes/.note.gnu.build-id\n")
    os.chmod(build_id_file, 0o644)

    # 3. Install qcom_glink_smem.ko in marble-overrides/ + modem-ipa/, update depmod.d & phone-core-typec.sh
    override_ko = payload / "lib/modules/7.2.8-marble-hadk2/marble-overrides/qcom_glink_smem.ko"
    shutil.copy2(glink_ko, override_ko)
    os.chmod(override_ko, 0o644)

    modem_ipa_glink = payload / "usr/share/marble-hadk2-dual/modem-ipa/qcom_glink_smem.ko"
    assert modem_ipa_glink.is_file()
    shutil.copy2(glink_ko, modem_ipa_glink)
    os.chmod(modem_ipa_glink, 0o644)

    depmod_conf = payload / "etc/depmod.d/10-marble-overrides.conf"
    depmod_conf.write_text(DEPMOD_OVERRIDE)
    os.chmod(depmod_conf, 0o644)

    # Update & verify all 4 entries in modem-ipa/ipa.sha256
    ipa_sha_file = payload / "usr/share/marble-hadk2-dual/modem-ipa/ipa.sha256"
    ipa_dir = ipa_sha_file.parent
    new_lines = []
    updated = 0
    for line in ipa_sha_file.read_text().splitlines():
        if not line.strip():
            continue
        _, rel = line.split(None, 1)
        if rel == "ipa.ko":
            new_lines.append(f"{ipa_sha}  {rel}")
            updated += 1
        elif rel == "qcom_glink_smem.ko":
            new_lines.append(f"{glink_sha}  {rel}")
            updated += 1
        else:
            new_lines.append(line)
    assert updated == 2
    ipa_sha_file.write_text("\n".join(new_lines) + "\n")
    os.chmod(ipa_sha_file, 0o644)
    for line in ipa_sha_file.read_text().splitlines():
        h, rel = line.split(None, 1)
        t = ipa_dir / rel
        assert t.is_file() and sha256(t) == h, f"ipa.sha256 mismatch: {rel}"

    # Update phone-core-typec.sh to load verified override qcom_glink_smem.ko
    typec_sh = payload / "usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-physical-radio/phone-core-typec.sh"
    typec_txt = typec_sh.read_text()
    assert typec_txt.count(OLD_TYPEC_INSMOD) == 1
    typec_txt = typec_txt.replace(
        OLD_TYPEC_INSMOD,
        NEW_TYPEC_INSMOD_TMPL.replace("__GLINK_SHA__", glink_sha),
        1,
    )
    typec_sh.write_text(typec_txt)
    os.chmod(typec_sh, 0o755)
    subprocess.run(["sh", "-n", str(typec_sh)], check=True)

    # 4. Add 96-marble-modem-wakeup.rules & update configure-fastwake
    udev_rule = payload / "etc/udev/rules.d/96-marble-modem-wakeup.rules"
    udev_rule.write_text(UDEV_MODEM_WAKEUP)
    os.chmod(udev_rule, 0o644)

    fastwake = payload / "usr/libexec/marble-hadk2-dual/configure-fastwake"
    fw_txt = fastwake.read_text()
    assert fw_txt.count(OLD_FASTWAKE_HEAD) == 1
    fw_txt = fw_txt.replace(OLD_FASTWAKE_HEAD, NEW_FASTWAKE_HEAD, 1)
    fastwake.write_text(fw_txt)
    os.chmod(fastwake, 0o755)
    subprocess.run(["sh", "-n", str(fastwake)], check=True)

    # 5. Rewrite SSR recovery block in both modem-start copies, unit-test parsers, update modem.sha256
    sup_modem = payload / "usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem-start"
    leg_modem = payload / "usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start"
    modem_sha = payload / "usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem.sha256"

    for p in (sup_modem, leg_modem):
        txt = p.read_text()
        s_idx = txt.index("ssr_wakelock_held=0\n")
        e_idx = txt.index("\nphase=supervise\n")
        txt = txt[:s_idx] + NEW_SSR_BLOCK + txt[e_idx:]
        p.write_text(txt)
        os.chmod(p, 0o755)
        subprocess.run(["sh", "-n", str(p)], check=True)
        unit_test_ofono_parsers(p)

    new_lines = []
    updated = 0
    for line in modem_sha.read_text().splitlines():
        if not line.strip():
            continue
        _, rel = line.split(None, 1)
        if rel == "/usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem-start":
            new_lines.append(f"{sha256(sup_modem)}  {rel}")
            updated += 1
        elif rel == "/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start":
            new_lines.append(f"{sha256(leg_modem)}  {rel}")
            updated += 1
        else:
            new_lines.append(line)
    assert updated == 2
    modem_sha.write_text("\n".join(new_lines) + "\n")
    os.chmod(modem_sha, 0o644)
    for line in modem_sha.read_text().splitlines():
        h, rel = line.split(None, 1)
        t = payload / rel.lstrip("/")
        if t.is_file():
            assert sha256(t) == h, f"modem.sha256 mismatch: {rel}"

    # 6. Update spec: Release 21 -> 22, %post smp2p-modem wakeup + udevadm reload, %files entries
    spec_path = dst22 / "SPECS/adaptation-marble-hadk2-dualboot.spec"
    spec = spec_path.read_text()
    assert "\nRelease: 21\n" in spec
    spec = spec.replace("\nRelease: 21\n", "\nRelease: 22\n", 1)

    anchor_post = "    [ -e /sys/devices/platform/gpio-keys/disabled_keys ] && chmod 0444 /sys/devices/platform/gpio-keys/disabled_keys 2>/dev/null || :\n"
    assert spec.count(anchor_post) == 1
    spec = spec.replace(
        anchor_post,
        anchor_post
        + "    [ -w /sys/bus/platform/devices/smp2p-modem/power/wakeup ] && printf 'enabled\\n' > /sys/bus/platform/devices/smp2p-modem/power/wakeup 2>/dev/null || :\n"
        + "    udevadm control --reload-rules >/dev/null 2>&1 || :\n",
        1,
    )

    anchor_udev = "%attr(0644,root,root) /etc/udev/rules.d/95-marble-gpio-keys-ro.rules\n"
    assert spec.count(anchor_udev) == 1
    spec = spec.replace(
        anchor_udev,
        anchor_udev + "%attr(0644,root,root) /etc/udev/rules.d/96-marble-modem-wakeup.rules\n",
        1,
    )

    anchor_override = "%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides/msm_kgsl.ko\n"
    assert spec.count(anchor_override) == 1
    spec = spec.replace(
        anchor_override,
        anchor_override + "%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides/qcom_glink_smem.ko\n",
        1,
    )
    spec_path.write_text(spec)

    # 7. Tar cleanly without macOS metadata and build RPM inside marble-hadk
    env = os.environ.copy()
    env["COPYFILE_DISABLE"] = "1"
    tar_path = W23 / "dualboot-22-src.tar"
    if tar_path.exists():
        tar_path.unlink()
    subprocess.run(
        ["tar", "--no-xattrs", "--no-mac-metadata", "-cf", str(tar_path), "-C", str(W23), "rpmbuild-dualboot-22"],
        check=True,
        env=env,
    )

    subprocess.run(["limactl", "shell", "marble-hadk", "--", "rm", "-rf", "/var/tmp/w23-dualboot22"], check=True)
    subprocess.run(["limactl", "shell", "marble-hadk", "--", "mkdir", "-p", "/var/tmp/w23-dualboot22"], check=True)
    subprocess.run(["limactl", "copy", str(tar_path), "marble-hadk:/var/tmp/w23-dualboot22/src.tar"], check=True)
    subprocess.run([
        "limactl", "shell", "marble-hadk", "--", "bash", "-lc",
        "set -euo pipefail; cd /var/tmp/w23-dualboot22; tar -xf src.tar; "
        "rpmbuild --define '_topdir /var/tmp/w23-dualboot22/rpmbuild-dualboot-22' "
        "--target aarch64-linux -bb rpmbuild-dualboot-22/SPECS/adaptation-marble-hadk2-dualboot.spec"
    ], check=True)

    rpm_out = W23 / "rpms/adaptation-marble-hadk2-dualboot-0.1-22.aarch64.rpm"
    subprocess.run([
        "limactl", "copy",
        "marble-hadk:/var/tmp/w23-dualboot22/rpmbuild-dualboot-22/RPMS/aarch64/adaptation-marble-hadk2-dualboot-0.1-22.aarch64.rpm",
        str(rpm_out),
    ], check=True)
    subprocess.run(["limactl", "shell", "marble-hadk", "--", "rm", "-rf", "/var/tmp/w23-dualboot22"], check=True)
    tar_path.unlink()

    # 8. Run packaging hygiene gate
    subprocess.run(["python3", str(TOOLS / "check-packaging-hygiene.py"), str(rpm_out)], check=True)
    print(f"DUALBOOT_22_OK rpm={rpm_out} size={rpm_out.stat().st_size} sha256={sha256(rpm_out)}")
    print(f"  ipa.ko sha256={ipa_sha} note_sha256={ipa_note_sha}")
    print(f"  qcom_glink_smem.ko sha256={glink_sha}")


if __name__ == "__main__":
    main()
