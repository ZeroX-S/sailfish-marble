#!/usr/bin/env python3
"""Rebuild adaptation-marble-halium-fingerprint-0.1-56.10.aarch64.rpm from 0.1-56.9.

Adds the missing `Requires: sailfish-devicelock-fpd` dependency and a `%posttrans`
self-heal for `/usr/lib64/qt5/plugins/devicelock/encpartition -> encsfa-fpd` and
`sailfish-devicelock-encsfa-fpd.service` (which the outgoing
`jolla-devicelock-{daemon,plugin}-encsfa` `%preun`/`%postun` scriptlets remove
during an in-transaction switch), while keeping every payload file byte-identical.
"""
import hashlib
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import tempfile

REPO = Path("/Users/zerox/WorkSpace/Sailfish OS")
REL_LOCAL = Path("/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-hadk2-v9-20261223")
W23 = Path("/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/wave23-full-hardening")
OLD_RPM = REL_LOCAL / "rpms/adaptation-marble-halium-fingerprint-0.1-56.9.aarch64.rpm"
OUT_RPM = W23 / "rpms/adaptation-marble-halium-fingerprint-0.1-56.10.aarch64.rpm"
SPEC_REPO = REPO / "hadk2/rpm/specs/adaptation-marble-halium-fingerprint.spec"
HYGIENE = REPO / "hadk2/platform/tools/check-packaging-hygiene.py"


def rpm_q(path: Path, *args: str) -> str:
    return subprocess.check_output(["rpm", "-qp", *args, str(path)], text=True)


def manifest(path: Path) -> dict[str, list[str]]:
    fields = (
        "FILENAMES", "FILESIZES", "FILEDIGESTS", "FILEFLAGS", "FILEMODES:octal",
        "FILEUSERNAME", "FILEGROUPNAME", "FILELINKTOS", "FILEMTIMES", "FILEVERIFYFLAGS",
    )
    fmt = "[" + "\t".join("%{" + f + "}" for f in fields) + "\\n]"
    return {
        row[0]: row[1:]
        for line in rpm_q(path, "--qf", fmt).splitlines()
        if (row := line.split("\t"))
    }


def scriptlet_spec(text: str) -> str:
    sections = {"postinstall": "post", "preuninstall": "preun", "postuninstall": "postun"}
    return re.sub(
        r"^(\w+) scriptlet \(using (/bin/sh)\):$",
        lambda m: "%" + sections[m[1]],
        text,
        flags=re.M,
    )


def main() -> None:
    assert OLD_RPM.is_file(), f"Missing baseline RPM: {OLD_RPM}"
    assert not rpm_q(OLD_RPM, "--triggers", "--filetriggers")
    before = manifest(OLD_RPM)

    with tempfile.TemporaryDirectory(prefix="marble-fp-56.10-") as td:
        top = Path(td)
        root = top / "payload"
        root.mkdir(parents=True)
        with subprocess.Popen(["rpm2cpio", str(OLD_RPM)], stdout=subprocess.PIPE) as p:
            subprocess.run(["bsdtar", "-xpf", "-", "-C", str(root)], stdin=p.stdout, check=True)
            assert p.wait() == 0

        spec = [
            "%global debug_package %{nil}",
            "%global __os_install_post %{nil}",
            "%global _build_id_links none",
            "%global _binary_payload w9.gzdio",
            "%global _buildhost marble-hadk2",
            "%global _rpmformat 4",
        ]
        for tag in ("NAME", "VERSION", "SUMMARY", "LICENSE", "GROUP", "URL"):
            val = rpm_q(OLD_RPM, "--qf", "%{" + tag + "}")
            if val != "(none)":
                spec.append(f"{tag.title()}: {val}")
        spec += ["Release: 56.10", "AutoReqProv: no"]

        req_seen = set()
        deps = rpm_q(OLD_RPM, "--qf", "[%{REQUIRENAME}\t%{REQUIREFLAGS}\t%{REQUIREVERSION}\\n]")
        for row in deps.splitlines():
            dep, flags_s, ver = row.split("\t")
            flags = int(flags_s)
            if dep.startswith("rpmlib(") or (dep == "/bin/sh" and flags & 256):
                continue
            op = {0: "", 2: " < ", 4: " > ", 8: " = ", 10: " <= ", 12: " >= "}[flags & 14]
            line = f"Requires: {dep}{op}{ver}"
            if line not in req_seen:
                req_seen.add(line)
                spec.append(line)
        if "Requires: sailfish-devicelock-fpd" not in req_seen:
            spec.append("Requires: sailfish-devicelock-fpd")

        spec.append("Provides: adaptation-marble-halium-fingerprint = 0.1-56.8")
        spec.append("Provides: adaptation-marble-halium-fingerprint = 0.1-56.9")

        spec += [
            "",
            "%description",
            rpm_q(OLD_RPM, "--qf", "%{DESCRIPTION}"),
            "",
            "%install",
            'mkdir -p "%{buildroot}"',
            'cp -a "%{_sourcedir}/payload/." "%{buildroot}/"',
        ]

        posttrans = """%posttrans
# When switching from jolla-devicelock-{daemon,plugin}-encsfa to
# sailfish-devicelock-fpd in a single transaction, the outgoing %preun/%postun
# removes the encpartition symlink and nemo-devicelock.service alias. Restore
# both cleanly once the transaction completes.
if [ -x /usr/lib64/qt5/plugins/devicelock/encsfa-fpd ]; then
    if [ ! -L /usr/lib64/qt5/plugins/devicelock/encpartition ] || \\
       [ "$(readlink /usr/lib64/qt5/plugins/devicelock/encpartition 2>/dev/null)" != "encsfa-fpd" ]; then
        ln -sfn encsfa-fpd /usr/lib64/qt5/plugins/devicelock/encpartition || :
    fi
    systemctl enable sailfish-devicelock-encsfa-fpd.service || :
    if [ -d /run/systemd/system ]; then
        systemctl daemon-reload || :
    fi
fi
"""
        spec += [scriptlet_spec(rpm_q(OLD_RPM, "--scripts")).rstrip(), posttrans]

        spec += ["", "%files", "%defattr(-,root,root,-)"]
        for path in sorted(before.keys()):
            mode = (root / path.lstrip("/")).lstat().st_mode
            flags = int(before[path][2])
            prefix = "%dir " if stat.S_ISDIR(mode) else ""
            if flags & 1:
                prefix += "%config(noreplace) " if flags & 16 else "%config "
            if flags & 4096:
                prefix += "%artifact "
            if flags & 2:
                prefix += "%doc "
            _, _, _, old_mode, user, group, *_ = before[path]
            perms = f"{int(old_mode, 8) & 0o7777:04o}"
            prefix += f"%attr({perms},{user},{group}) "
            spec.append(prefix + path)

        spec_text = "\n".join(spec) + "\n"
        spec_tmp = top / "adaptation-marble-halium-fingerprint.spec"
        spec_tmp.write_text(spec_text)

        env = {**os.environ, "OMP_NUM_THREADS": "1", "COPYFILE_DISABLE": "1"}
        subprocess.run(
            [
                "rpmbuild", "-bb", "--target", "aarch64-linux-gnu",
                "--define", f"_topdir {top}",
                "--define", f"_sourcedir {top}",
                "--define", "_smp_build_ncpus 1",
                str(spec_tmp),
            ],
            check=True,
            env=env,
        )

        built, = (top / "RPMS/aarch64").glob("*.rpm")
        assert rpm_q(built, "--qf", "%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}") == "adaptation-marble-halium-fingerprint-0.1-56.10.aarch64"

        after = manifest(built)
        assert set(before.keys()) == set(after.keys()), "Payload path set mismatch"
        for path, old_e in before.items():
            new_e = after[path]
            assert old_e[1] == new_e[1], f"Digest mismatch on {path}"
            assert old_e[2:7] == new_e[2:7] and old_e[8] == new_e[8], f"Metadata mismatch on {path}: {old_e} vs {new_e}"

        OUT_RPM.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(built, OUT_RPM)
        SPEC_REPO.write_text(spec_text)

    subprocess.run(["python3", str(HYGIENE), str(OUT_RPM)], check=True)
    digest = hashlib.sha256(OUT_RPM.read_bytes()).hexdigest()
    print(f"BUILT_OK: {OUT_RPM}")
    print(f"SHA256={digest} SIZE={OUT_RPM.stat().st_size}")


if __name__ == "__main__":
    main()
