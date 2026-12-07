#!/usr/bin/env bash
set -Eeuo pipefail
trap 'printf "Build failed at line %s while running %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR
export LC_ALL=C TZ=UTC
umask 022
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
base_sha=1b85c696ec359f756502d442bfe660c2a3c5f8f715c8d3079252fc8388389db6
base_db_sha=c269de18b6316e897ed9a7f5391fa0eb612c0c0dad3dd4f67abbc64c573f6ffe
release=5.10.245-gki-g992742f9cdcc
if [[ ${1:-} != --lima ]]; then
    project=$(cd "$scripts/../.." && pwd)
    revision=${MARBLE_PACKAGING_REVISION:-v2}
    [[ $revision =~ ^v[0-9]+$ ]]
    output=$project/work/builds/marble-rootfs-$revision
    repo=$project/work/builds/marble-rpms-$revision
    input=${1:-}
    mkdir -p "$output/evidence"
    work=/var/lib/marble-hadk/build-p11-packaging
    limactl shell marble-hadk -- sudo install -d -o 501 -g 1000 "$work"
    job=$(limactl shell marble-hadk -- mktemp -d "$work/root.XXXXXX")
    trap 'limactl shell marble-hadk -- sudo python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$job"' EXIT
    if [[ -n $input ]]; then
        limactl shell marble-hadk -- bash -c 'cat > "$1/base.tar.gz"' _ "$job" < "$input"
    else
        limactl shell marble-hadk -- cp --reflink=auto \
            /var/lib/marble-hadk/sfos-5322/native-runtime-final/rootfs.tar.gz "$job/base.tar.gz"
    fi
    COPYFILE_DISABLE=1 tar --no-xattrs --no-acls -C "$repo" -cf - repo marble-nevra.tsv rpm-files.tsv |
        limactl shell marble-hadk -- tar -xf - -C "$job"
    COPYFILE_DISABLE=1 tar --no-xattrs --no-acls -C "$scripts" -cf - build-rootfs.sh verify-clean-flash.sh sfos-5.3.0.22-nevra.txt stock-rpms.list stock-rpms.lock |
        limactl shell marble-hadk -- tar -xf - -C "$job"
    limactl shell marble-hadk -- mkdir -p "$job/stock-rpms" "$job/output/evidence"
    cd "$project"
    stock_seen=()
    while IFS= read -r pattern; do
        [[ $pattern != '' && $pattern != \#* ]] || continue
        if [[ $pattern == /* ]]; then
            limactl shell marble-hadk -- bash -c '
                compgen -G "$1" | while IFS= read -r rpm; do
                    cp -- "$rpm" "$2/stock-rpms/"
                    printf "%s\t%s\n" "${rpm##*/}" "$rpm"
                done
                test "${PIPESTATUS[0]}" = 0
            ' _ "$pattern" "$job" </dev/null
        else
            shopt -s nullglob
            matches=( $pattern )
            (("${#matches[@]}" > 0))
            rpms=()
            for rpm in "${matches[@]}"; do
                for seen in "${stock_seen[@]+"${stock_seen[@]}"}"; do
                    [[ $rpm != "$seen" ]] || continue 2
                done
                stock_seen+=("$rpm")
                rpms+=("$rpm")
            done
            [[ ${rpms[0]+matched} ]] || continue
            COPYFILE_DISABLE=1 tar --no-xattrs --no-acls -cf - "${rpms[@]}" |
                limactl shell marble-hadk -- tar -xf - --strip-components="$(awk -F / '{print NF-1}' <<< "$pattern")" -C "$job/stock-rpms"
            printf '%s\n' "${rpms[@]}" | awk -F / '{print $NF "\t" $0}'
        fi
    done < "$scripts/stock-rpms.list" | limactl shell marble-hadk -- bash -c 'cat > "$1/stock-sources.tsv"' _ "$job"
    rc=0
    limactl shell marble-hadk -- sudo bash "$job/build-rootfs.sh" --lima "$revision" 2>&1 | tee "$output/evidence/build-rootfs.log" || rc=$?
    limactl shell marble-hadk -- tar -C "$job/output" -cf - . | tar -xf - -C "$output"
    exit "$rc"
fi

[[ $EUID == 0 && $(uname -m) == aarch64 ]]
archive=sailfish-marble-5.3.0.22-${2:?missing packaging revision}-rootfs.tar.zst
cd "$scripts"
root=$PWD/rootfs
input=$PWD/base-runtime
complete=/var/lib/marble-hadk/sfos-5322/rootfs/marble-5322
evidence=$PWD/output/evidence
mkdir -p "$input" "$root"
printf '%s  %s\n' "$base_sha" base.tar.gz "$base_db_sha" "$complete/var/lib/rpm/Packages.db" | sha256sum -c
tar --acls --xattrs --xattrs-include='*' --numeric-owner -xzf base.tar.gz -C "$input"
chroot "$input" /bin/rpm --version
chroot "$input" /usr/bin/systemctl --version
# The supplied runtime archive omits the package database and many stock RPM
# payloads. The original 466-package installation in Lima supplies the closure.
# Assert the package set and protected paths before copying the install tree.
chroot "$complete" rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' |
    sort > "$evidence/stock-base-nevra.txt"
sort sfos-5.3.0.22-nevra.txt | diff -u - "$evidence/stock-base-nevra.txt"
graphics=(
    /usr/lib64/libEGL.so.1 /usr/lib64/libEGL.so.1.0.0
    /usr/lib64/libGLESv2.so.2 /usr/lib64/libGLESv2.so.2.0.0
)
for path in /etc/sailfish-release /etc/os-release "${graphics[@]}"; do
    cmp "$input$path" "$complete$path"
    if [[ -L "$input$path" ]]; then
        [[ $(readlink "$input$path") == "$(readlink "$complete$path")" ]]
    fi
done
rsync -aHAXx --numeric-ids \
    --exclude=/var/cache/zypp/** --exclude=/var/log/zypp/ --exclude=/var/log/zypper.log \
    --exclude=/var/lib/zypp/AnonymousUniqueId --exclude=/var/lib/systemd/random-seed \
    --exclude=/var/cache/PackageKit/** "$complete/" "$root/"
(
    cd "$root"
    sha256sum "${graphics[@]#/}"
) > "$evidence/graphics.sha256"
for path in "${graphics[@]}"; do
    if [[ -L "$root$path" ]]; then
        printf '%s %s\n' "$path" "$(readlink "$root$path")"
    fi
done > "$evidence/graphics-links.txt"
install -d -m 0755 "$root/var/tmp/marble-rpm-transaction"
txn=/var/tmp/marble-rpm-transaction
stock_txn=()
official_ux=()
install -d "$root$txn/device-lock" "$root$txn/repos"
while IFS=$'\t' read -r filename source; do
    rpm_file=$PWD/stock-rpms/$filename
    rpm -K --nosignature "$rpm_file" >/dev/null
    name=$(rpm -qp --qf '%{NAME}' "$rpm_file")
    case "$source" in
        work/builds/sfos-5.3.0.22-official-ux-rpms/*) official_ux+=("$name") ;;
    esac
    if chroot "$root" rpm -q "$name" >/dev/null; then
        action=base
    else
        action=transaction
        install -m 0644 "$rpm_file" "$root$txn/$filename"
        case "$name" in
            sailfish-devicelock-fpd|sailfish-devicelock-libs)
                mv "$root$txn/$filename" "$root$txn/device-lock/" ;;
            *) stock_txn+=("$txn/$filename") ;;
        esac
    fi
    printf '%s\t%s\t%s\t%s\n' "$(sha256sum "$rpm_file" | cut -d ' ' -f1)" "$action" "$filename" "$source"
done < <(sort -u stock-sources.tsv) > "$evidence/stock-rpm-provenance.tsv"
cut -f1,3,4 "$evidence/stock-rpm-provenance.tsv" | diff -u stock-rpms.lock -
marble_txn=()
(cd repo && sha256sum --quiet -c SHA256SUMS)
for rpm_file in repo/*.rpm; do
    filename=${rpm_file##*/}
    install -m 0644 "$rpm_file" "$root$txn/$filename"
    marble_txn+=("$txn/$filename")
done
echo 'Checking dependency and file conflicts with Sailfish RPM' 
chroot "$root" /bin/rpm -Uvh --test "${stock_txn[@]}" "${marble_txn[@]}"
echo "marble_${2}_rpm_transaction_test=pass"
# Install board accounts before official NFC/fingerprint RPM payload ownership
# is resolved. Check the rest of the same, previously tested set normally.
remaining=()
for package in "${marble_txn[@]}"; do
    case "$package" in
        "$txn"/droid-config-marble-*) chroot "$root" /bin/rpm -Uvh "$package" ;;
        *) remaining+=("$package") ;;
    esac
done
chroot "$root" /bin/rpm -Uvh "${stock_txn[@]}" "${remaining[@]}"
cat > "$root$txn/repos/fingerprint.repo" <<EOF
[fingerprint]
name=Pinned Sailfish fingerprint Device Lock RPMs
type=plaindir
baseurl=dir:$txn/device-lock
enabled=1
gpgcheck=0
EOF
zypp=(chroot "$root" zypper --non-interactive --reposd-dir "$txn/repos"
    --cache-dir "$txn/cache" --pkg-cache-dir "$txn/cache/packages"
    --solv-cache-dir "$txn/cache/solv" --raw-cache-dir "$txn/cache/raw")
packages=(sailfish-devicelock-fpd sailfish-devicelock-libs
    -jolla-devicelock-daemon-encsfa -jolla-devicelock-plugin-encsfa)
"${zypp[@]}" refresh
"${zypp[@]}" --no-refresh --xmlout install --dry-run --download-only --no-recommends -- "${packages[@]}" > "$evidence/devicelock-plan.xml"
python3 - "$evidence/devicelock-plan.xml" <<'PYXML'
import sys
import xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1])
assert not root.findall(".//fileconflict")
plan = root.find(".//install-summary")
expected = {
    "to-install": {"sailfish-devicelock-fpd", "sailfish-devicelock-libs"},
    "to-remove": {"jolla-devicelock-daemon-encsfa", "jolla-devicelock-plugin-encsfa"},
}
assert plan.get("packages-to-change") == "4"
for action, names in expected.items():
    assert {item.get("name") for item in plan.findall(f"{action}/solvable")} == names
PYXML
"${zypp[@]}" --no-refresh install --download-in-advance --no-recommends -- "${packages[@]}"
# The outgoing ENCSFA plugin's postun removes the shared encpartition link
# after the solver installs its FPD replacement. Replay the original signed
# FPD payload once the outgoing package and its scriptlet are gone.
fpd=("$root$txn/device-lock"/sailfish-devicelock-fpd-*.rpm)
[[ ${#fpd[@]} == 1 && -f "${fpd[0]}" ]]
chroot "$root" /bin/rpm -Uvh --test --replacepkgs "${fpd[0]#"$root"}"
chroot "$root" /bin/rpm -Uvh --replacepkgs "${fpd[0]#"$root"}"
chroot "$root" /bin/rpm -V sailfish-devicelock-fpd sailfish-devicelock-libs
python3 -c 'import shutil,sys; shutil.rmtree(sys.argv[1])' "$root$txn"

# RPM leaves the base image's %config(noreplace) file in place. Seed an empty
# SSU configuration with the Store enabled, then let SSU migrate its defaults
# and generate the release repositories for the same version as the rootfs.
ssu_config=$root/etc/ssu/ssu.ini
rm -f -- "$ssu_config.rpmnew" "$root"/etc/zypp/repos.d/ssu_*.repo "$root/var/cache/ssu/repos.ini"
printf '[General]\nenabled-repos=store\n' > "$ssu_config"
chroot "$root" /usr/bin/ssu domain sales
chroot "$root" /usr/bin/ssu re 5.3.0.22
chroot "$root" /usr/bin/ssu ur
chroot "$root" /bin/chown root:ssu /etc/ssu/ssu.ini
chmod 0664 "$ssu_config"

rm -f -- "$root/var/lib/zypp/AnonymousUniqueId"
find "$root/var/cache/zypp" "$root/etc/zypp/credentials.d" -mindepth 1 -delete
chroot "$root" /usr/bin/ssu-sysinfo --model > "$evidence/ssu-model.txt" 2> "$evidence/ssu-model.stderr.txt"
if grep -Fq 'expected ssu config version 15' "$evidence/ssu-model.stderr.txt"; then
    cat "$evidence/ssu-model.stderr.txt" >&2
    exit 1
fi
# SSU touches the installed defaults during migration. Restore the RPM
# timestamp before verifying the vendor package, including config mode/group.
ssu_defaults=/usr/share/ssu/ssu-defaults.ini
mtime=$(chroot "$root" rpm -q --qf '[%{FILENAMES} %{FILEMTIMES}\n]' ssu-vendor-data-jolla |
    awk -v path="$ssu_defaults" '$1 == path {print $2}')
[[ $mtime =~ ^[0-9]+$ ]]
touch -d "@$mtime" "$root$ssu_defaults"
if chroot "$root" rpm -V ssu-vendor-data-jolla > "$evidence/rpm-verify-ssu-vendor-data-jolla.txt"; then
    test ! -s "$evidence/rpm-verify-ssu-vendor-data-jolla.txt"
else
    [[ $? == 1 ]]
    # The pin and repository list may differ from the packaged config.
    # Permit only size, digest or timestamp differences on that one file.
    awk '
        $1 !~ /^[.S]\.[.5]\.\.\.\.[.T]\.$/ || $2 != "c" || $3 != "/etc/ssu/ssu.ini" || NF != 3 { bad = 1 }
        END { exit (NR != 1 || bad) }
    ' "$evidence/rpm-verify-ssu-vendor-data-jolla.txt" || {
        cat "$evidence/rpm-verify-ssu-vendor-data-jolla.txt" >&2
        exit 1
    }
fi

# Preset the board policy with the target systemctl and retain stock enables.
while read -r action unit instance; do
    [[ $action != \#* && -n $unit ]] || continue
    if [[ -n $instance ]]; then unit=${unit/@./@$instance.}; fi
    [[ -e "$root/usr/lib/systemd/system/$unit" || -n $instance ]] || continue
    chroot "$root" /usr/bin/systemctl --root=/ preset "$unit"
done < "$root/usr/lib/systemd/system-preset/80-marble.preset"
chroot "$root" /usr/bin/systemctl --root=/ is-enabled \
    marble-fingerprint-ssd.service marble-hal-mounts.service marble-camera-hal.socket \
    marble-droidmedia-codec.socket marble-cpu-governor.service marble-suspend-config.service \
    marble-geoclue-bridge.socket
systemd-tmpfiles --root="$root" --create "$root/usr/lib/tmpfiles.d/80-marble.conf"
# Mirror the boot v5 root check using the installed executable and rescue link.
chroot "$root" /bin/sh -ec '
    grep -qx ID=sailfishos /etc/sailfish-release
    if ! test -x /usr/sbin/usb-moded; then
        test -x /usr/local/libexec/marble-usb-ecm-setup
        test -f /etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service
    fi
    for entry in dev proc sys run; do
        test -d "/$entry" && test ! -L "/$entry" || exit 1
    done
'
chroot "$root" test -x /usr/sbin/usb-moded
chroot "$root" test -x /usr/local/libexec/marble-usb-ecm-setup
chroot "$root" test -f /etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service
grep -Fx 'TimeUpdates=auto' "$root/var/lib/connman/settings"
[[ -d "$root/usr/share/themes/sailfish-default/silica/z2.0/icons" ]]
chroot "$root" /sbin/modprobe -c > "$evidence/modprobe-config.txt"
grep -Fx 'options mtdoops mtddev=marble-unassigned' "$evidence/modprobe-config.txt"
while IFS= read -r -d "" module; do
    vermagic=$(modinfo -F vermagic "$module")
    [[ $vermagic == "$release "* ]]
    printf '%s\t%s\n' "${module#"$root"}" "$vermagic"
done < <(find "$root/lib/modules/$release" -name '*.ko' -print0 | sort -z) > "$evidence/kernel-vermagic.tsv"
[[ $(wc -l < "$evidence/kernel-vermagic.tsv") -eq 235 ]]
system_map=/var/lib/marble-hadk/marble-core-pidns/System.map
symvers=/var/lib/marble-hadk/build-camera-suspend/effective.symvers
printf '%s  %s\n' \
    3acb7045888572aceeab8a061cb4f5c2afcad177acc38e51a1fd6c394b1cc2bf "$system_map" \
    db535523567b9d54f41ebe91b81da77cf74a3160671487b164b8b76a73176e6b "$symvers" |
    sha256sum -c | tee "$evidence/kernel-abi-inputs.txt"
# kmod takes -F and -E in separate invocations.
depmod -e -F "$system_map" -b "$root" "$release" > "$evidence/depmod-symbols.txt" 2>&1
depmod -e -E "$symvers" -b "$root" "$release" > "$evidence/depmod-versions.txt" 2>&1
[[ ! -s "$evidence/depmod-symbols.txt" && ! -s "$evidence/depmod-versions.txt" ]]
chroot "$root" /sbin/depmod -a "$release"
chroot "$root" /usr/bin/dconf update
chroot "$root" /sbin/ldconfig
chroot "$root" /sbin/ldconfig -p > "$evidence/ldconfig.txt"
chroot "$root" /sbin/modinfo -k "$release" ir_spi > "$evidence/modinfo-ir-spi.txt"
chroot "$root" /sbin/modinfo -k "$release" goodix_tee > "$evidence/modinfo-goodix-tee.txt"
chroot "$root" rpm -qa --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > output/rpm-manifest.txt
cut -f1 marble-nevra.tsv > "$evidence/marble-packages.txt"
mapfile -t marble < "$evidence/marble-packages.txt"
# The official SSU refresh touches board-mapping mtimes during installation.
# Restore the packaged timestamp so strict RPM verification checks all fields.
board=/usr/share/ssu/board-mappings.d/90-marble.ini
mtime=$(chroot "$root" rpm -q --qf '[%{FILENAMES} %{FILEMTIMES}\n]' droid-config-marble |
    awk -v path="$board" '$1 == path {print $2}')
[[ $mtime =~ ^[0-9]+$ ]]
touch -d "@$mtime" "$root$board"
chroot "$root" rpm -V "${marble[@]}" > "$evidence/rpm-verify-marble.txt"
chroot "$root" rpm -Va 'sailjail*' 'firejail*' 'mesa-llvmpipe-*' 'ngfd' > "$evidence/rpm-verify-protected.txt"
if [[ $2 == v6 || ${#official_ux[@]} -gt 0 ]]; then
    ((${#official_ux[@]} > 0))
    # Gallery's stock scriptlet alters only the sample media timestamps.
    chroot "$root" rpm --restore sailfish-content-gallery-default
    # SimKit's mutable launcher placeholder is created by marble-hw-prep.
    # The stock scriptlet creates an empty ghost file at install time.
    [[ ! -s "$root/usr/share/applications/simkit.desktop" ]]
    unlink "$root/usr/share/applications/simkit.desktop"
    printf '%s\n' "${official_ux[@]}" | sort > "$evidence/official-ux-package-names.txt"
    chroot "$root" rpm -V "${official_ux[@]}" > "$evidence/rpm-verify-official-ux.txt"
    test ! -s "$evidence/rpm-verify-official-ux.txt"
    echo "marble_${2}_rpm_verify_official_ux=pass|packages=${#official_ux[@]}"
fi
chroot "$root" /bin/sh -s -- "$release" < verify-clean-flash.sh > "$evidence/clean-flash-gates.txt" 2>&1
chroot "$root" rpm -Va > "$evidence/rpm-verify-all.txt" || :
# Ignore shared directories and RPM ghosts. The official Calligra RPMs
# co-own identical icons, which RPM accepts in the same transaction.
chroot "$root" rpm -qa --qf '[%{=NAME}\t%{FILEFLAGS}\t%{FILEMODES:perms}\t%{FILENAMES}\t%{FILEDIGESTS}\t%{FILELINKTOS}\t%{FILEUSERNAME}\t%{FILEGROUPNAME}\t%{FILEMTIMES}\t%{FILESTATES}\n]' |
    awk -F '\t' '
        $3 ~ /^[-l]/ && int($2/64)%2 == 0 && length($4)>0 && $10==0 {
            total++
            payload = $3 FS $5 FS $6 FS $7 FS $8 FS $9
            if ($4 in owners && owners[$4] != $1) {
                owner_pair = owners[$4] " " $1
                if ($4 ~ /^\/usr\/share\/icons\/hicolor\/[^/]+\/apps\/calligra(sheets|stage|words)[.](png|svgz)$/ &&
                    owner_pair ~ /^calligra-(data (calligra-(sheets|stage|words)-core)|(sheets|stage|words)-core calligra-data)$/ &&
                    payload == payloads[$4]) {
                    print "identical_calligra_icon", $4, owner_pair
                    shared++
                } else {
                    print "conflict", $4, owner_pair
                    conflicts++
                }
            }
            owners[$4]=$1
            payloads[$4]=payload
        }
        END {
            print "concrete_files=" total+0, "identical_shared_icons=" shared+0, "ownership_conflicts=" conflicts+0
            exit (total == 0 || conflicts != 0)
        }
    ' > "$evidence/all-rpm-file-conflicts.txt"
chroot "$root" rpm -qf "${graphics[@]}" /etc/sailfish-release /etc/os-release \
    /etc/sailjail/permissions/Base.permission > "$evidence/protected-owners.txt"
(cd "$root" && sha256sum -c "$evidence/graphics.sha256")
{
    printf 'Marble files from installed RPM headers (mode, owner, group, digest, link, path)\n'
    for name in "${marble[@]}"; do
        printf '\n[%s]\n' "$name"
        chroot "$root" rpm -q --qf '[%{FILEMODES:perms}\t%{FILEUSERNAME}:%{FILEGROUPNAME}\t%{FILEDIGESTS}\t%{FILELINKTOS}\t%{FILENAMES}\n]' "$name"
    done
    printf '\nOffline systemd vendor activation links\n'
    find "$root/etc/systemd/system" -type l -printf '/etc/systemd/system/%P -> %l\n' | sort
} > output/file-ownership-audit.txt

find "$root" -xdev \( -iname '*silisili*' -o -name 'ssh_host_*' -o -name authorized_keys \
    -o -name '.jolla-startupwizard*-done' -o -name 'jolla-startupwizard*-done' \
    -o -name marble-camera-hal@.service -o -iname '*marble-camera-viewfinder-v[12]*' \
    -o -iname '*marble-volte-trial*' -o -iname '*marble-geoclue-trial*' \
    -o -name marble-efs-approved-backup -o -name marble-hal.erofs \
    -o -name wlan_mac.bin -o -name AnonymousUniqueId -o -path '*/marble-usb-ecm/*' \) -printf '%P\n' > "$evidence/forbidden-files.txt"
[[ ! -s "$evidence/forbidden-files.txt" ]]
for dir in /usr/lib/modules-load.d /etc/modules-load.d /lib/modules-load.d /etc/modprobe.d /lib/modprobe.d; do
    if [[ -d "$root$dir" ]] && grep -iRE '^[[:space:]]*[^#[:space:]].*vpu[-_]?20|^[[:space:]]*vpu[-_]?20' "$root$dir"; then
        exit 1
    fi
done
zypp_state=$(find "$root/var/cache/zypp" "$root/etc/zypp/credentials.d" -mindepth 1 -print -quit)
[[ -z $zypp_state ]]
# Remove temporary state written by package-manager scriptlets in the freshly
# created home directories. A packaged home file requires explicit review.
while IFS= read -r -d "" path; do
    relative=${path#"$root"}
    case "$relative" in
        /root/.tcshrc|/root/.cshrc|/root/.bashrc|/root/.bash_profile|/root/.bash_logout)
            cmp "$complete$relative" "$path"
            chroot "$root" rpm -qf --qf '%{NAME}\n' "$relative" | grep -qx rootfiles
            continue ;;
    esac
    if chroot "$root" rpm -qf "$relative" >/dev/null 2>&1; then
        printf 'Unexpected packaged file under a home directory: %s\n' "$relative" >&2
        exit 1
    fi
    printf '%s\n' "$relative"
    unlink "$path"
done < <(find "$root/home" "$root/root" -xdev -type f -print0) > "$evidence/scrubbed-home-state.txt"
[[ -z $(find "$root/home" -xdev -type f -print -quit) ]]
{
    backend=/usr/lib64/qt5/plugins/video/declarativevideobackend/libgstmarblevideobackend.so
    compositor=/marble-direct-qt/lib/libQt5Compositor.so.5.6.3
    lipstick=/etc/systemd/user/lipstick.service.d/90-marble.conf
    connman_conf=/etc/connman/main.conf.d/90-marble.conf
    hw_settings=/usr/share/csd/settings.d/hw-settings.ini
    ofono_conf=/etc/ofono/main.conf
    ofono_prov=/var/lib/ofono/provisioning
    ims_ext=/usr/lib64/ofono/plugins/binder-ext-qti.so
    fp_run_hal=/usr/libexec/marble-fingerprint/run-hal
    fp_props=/usr/libexec/marble-fingerprint/hal.properties
    fp_log=/usr/libexec/marble-fingerprint/startup-log
    for entry in \
        "$backend:adaptation-marble-camera" \
        "$compositor:adaptation-marble-graphics" \
        "$lipstick:adaptation-marble-graphics" \
        "$connman_conf:droid-config-marble" \
        "$hw_settings:droid-config-marble" \
        "$ofono_conf:adaptation-marble-modem" \
        "$ofono_prov:adaptation-marble-modem" \
        "$ims_ext:adaptation-marble-modem" \
        "$fp_run_hal:adaptation-marble-fingerprint" \
        "$fp_props:adaptation-marble-fingerprint" \
        "$fp_log:adaptation-marble-fingerprint"; do
        path=${entry%:*}
        [[ -f "$root$path" ]]
        owner=$(chroot "$root" rpm -qf --qf '%{NAME}\n' "$path")
        [[ $owner == "${entry##*:}" ]]
        printf '%s owner=%s\n' "$path" "$owner"
    done
    grep -Fq 'OnlineCheckInitialInterval = 1' "$root$connman_conf"
    grep -Fq 'OnlineCheckMaxInterval = 12' "$root$connman_conf"
    grep -Fq 'Ipv4StatusUrl = http://connect.rom.miui.com/generate_204' "$root$connman_conf"
    grep -Fq 'Ipv6StatusUrl = http://connectivitycheck.platform.hicloud.com/generate_204' "$root$connman_conf"
    grep -Fq 'DefaultAutoConnectTechnologies = wifi,ethernet,cellular' "$root$connman_conf"
    chroot "$root" /usr/bin/ssu-sysinfo --has-hw-feature=Feature_Battery
    chroot "$root" /usr/bin/ssu-sysinfo --has-hw-feature=Feature_USBCharging
    chroot "$root" /usr/bin/ssu-sysinfo --has-hw-feature=Feature_FingerprintSensor
    printf 'ssu-sysinfo features=battery,usb_charging,fingerprint_sensor\n'
    grep -Fq 'AutoSelectDataSim=always' "$root$ofono_conf"
    grep -Fq '[operator:460,09]' "$root$ofono_prov"
    grep -Fq 'internet.AccessPointName=3gnet' "$root$ofono_prov"
    grep -aFq 'binder_ext_sms_get_type' "$root$ims_ext"
    grep -Fq 'ufs-bsg0' "$root$fp_run_hal"
    grep -Fq '0:0:0:49476' "$root$fp_run_hal"
    grep -Fq 'chown 0:1000' "$root$fp_run_hal"
    grep -Fq 'fingerprint child exited wait_status=' "$root$fp_run_hal"
    grep -aFq 'ro.vendor.extension_library' "$root$fp_props"
    grep -aFq 'libqti-perfd-client.so' "$root$fp_props"
    grep -aFq 'goodix_perf_callbacks_ready' "$root$fp_log"
    if grep -nE '(^|[[:space:]"=])MESA_VK_WSI_DEBUG=([[:space:]"]|$)' "$root$lipstick"; then
        printf 'Empty MESA_VK_WSI_DEBUG in %s\n' "$lipstick" >&2
        exit 1
    fi
    printf '%s empty_mesa_vk_wsi_debug=absent\n' "$lipstick"
    connman=/home/.system/var/lib/connman
    if [[ -d "$root$connman" ]]; then
        profiles=$(find "$root$connman/" -type d -name 'wifi_*' -print -quit)
        if [[ -n $profiles ]]; then
            printf 'Unexpected ConnMan Wi-Fi profile: %s\n' "${profiles#"$root"}" >&2
            exit 1
        fi
    fi
    printf '%s wifi_profile_directories=absent\n' "$connman"
} > "$evidence/packaging-regressions.txt"
[[ -z $(find "$root/usr/share/marble-hal" -mindepth 1 -print -quit) ]]
grep -Fx 'VERSION_ID=5.3.0.22' "$root/etc/sailfish-release"
grep -Fx 'ID=marble' "$root/etc/hw-release"
find "$root" -xdev -printf '%P\t%y\t%m\t%U:%G\t%l\n' | sort > "$evidence/rootfs-file-list.tsv"
tar --format=pax --pax-option=delete=atime,delete=ctime --sort=name \
    --acls --xattrs --xattrs-include='*' --selinux --numeric-owner --one-file-system \
    -C "$root" -cf - . | zstd --quiet -T2 -9 -o "output/$archive"
(cd output && sha256sum "$archive" rpm-manifest.txt file-ownership-audit.txt > SHA256SUMS)
