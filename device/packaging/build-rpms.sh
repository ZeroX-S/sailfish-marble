#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=1796342400
umask 022

scripts=$(cd -- "$(dirname -- "$0")" && pwd)
if [[ ${1:-} != --lima ]]; then
    project=$(cd "$scripts/../.." && pwd)
    revision=${MARBLE_PACKAGING_REVISION:-v2}
    [[ $revision =~ ^v[0-9]+$ ]]
    output=${MARBLE_RPM_OUTPUT:-$project/work/builds/marble-rpms-$revision}
    mkdir -p "$output"
    stage=$(mktemp -d "$output/.build.XXXXXX")
    trap 'rm -rf -- "$stage"' EXIT
    python3 "$scripts/stage-payloads.py" "$stage"
    cmp "$scripts/marble-sources.tsv" "$stage/source-lock.tsv"
    cp -R "$scripts/specs" "$scripts/run-as-sailfish.c" "$scripts/marble-h264-compat.c" "$scripts/build-rpms.sh" "$stage"
    vm=/var/lib/marble-hadk/build-p11-packaging
    limactl shell marble-hadk -- sudo install -d -o 501 -g 1000 "$vm"
    job=$(limactl shell marble-hadk -- mktemp -d "$vm/rpm.XXXXXX")
    trap 'limactl shell marble-hadk -- rm -rf -- "$job"; rm -rf -- "$stage"' EXIT
    COPYFILE_DISABLE=1 tar --no-xattrs --no-acls -C "$stage" -cf - . |
        limactl shell marble-hadk -- tar -xf - -C "$job"
    limactl shell marble-hadk -- bash "$job/build-rpms.sh" --lima
    limactl shell marble-hadk -- tar -C "$job" -cf - repo receipts |
        tar -xf - -C "$stage"
    if [[ -d "$output/repo" ]]; then mv "$output/repo" "$stage/previous-repo"; fi
    mv "$stage/repo" "$output/repo"
    cp "$stage"/receipts/* "$stage/inventory.tsv" "$stage/source-lock.tsv" "$output/"
    exit
fi

[[ $(uname -m) == aarch64 ]]
cd "$scripts"
mkdir -p files rpmbuild repo receipts
gcc -static -O2 -Wall -Wextra -Werror -s run-as-sailfish.c     -o payload/droid-config-marble/usr/local/libexec/run-as-sailfish
printf '%s\n' 'droid-config-marble owns /usr/local/libexec/run-as-sailfish, compiled from run-as-sailfish.c'     >> receipts/build-provenance.txt
bridge=payload/adaptation-marble-gnss/usr/libexec/marble-geoclue/bridge
mkdir -p "$(dirname "$bridge")"
gcc -static -O2 -Wall -Wextra -Werror -s marble-geoclue-bridge.c -o "$bridge"
printf '%s\n' 'adaptation-marble-gnss owns /usr/libexec/marble-geoclue/bridge, compiled from marble-geoclue-bridge.c' \
    >> receipts/build-provenance.txt

# Register the public encoder name while keeping the verified v3 encoder and
# its original marbleopenh264enc factory byte-for-byte.
sdk=/var/lib/marble-hadk/build-camera-viewfinder/root
camera=payload/adaptation-marble-camera/usr/libexec/marble-camera-capture-v3/camera
encoder=$camera/openh264
cc --sysroot="$sdk" -O2 -fPIC -Wall -Wextra -Werror -shared \
    -I"$sdk/usr/include/gstreamer-1.0" -I"$sdk/usr/include/glib-2.0" \
    -I"$sdk/usr/lib64/glib-2.0/include" -L"$sdk/usr/lib64" -L"$encoder" \
    -Wl,-z,defs,-z,relro,-z,now,-rpath,'$ORIGIN' \
    -Wl,-rpath-link,"$sdk/usr/lib64:$sdk/lib64:$encoder" \
    marble-h264-compat.c -l:libgstmarbleh264.so -lgstreamer-1.0 \
    -o "$encoder/libgstmarbleh264compat.so"
(
    cd "$camera"
    find . -type f ! -name SHA256SUMS -printf '%P\0' | sort -z | xargs -0 sha256sum > SHA256SUMS
)
printf '%s\n' 'adaptation-marble-camera owns the compiled marbleh264enc compatibility factory' \
    >> receipts/build-provenance.txt

for package in payload/*; do
    name=${package##*/}
    (
        cd "$package"
        find . -mindepth 1 ! -type d -printf '%P\n' | sort |
            while IFS= read -r file; do
                case "$file" in
                    etc/*) printf '%%config(noreplace) /%s\n' "$file" ;;
                    *) printf '/%s\n' "$file" ;;
                esac
            done
        find . -mindepth 1 -type d -empty -printf '%%dir /%P\n'
    ) > "files/$name"
    find "$package" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
done
for spec in specs/*.spec; do
    printf 'Building %s\n' "${spec##*/}"
    rpmbuild -bb --target aarch64 \
        --define "_topdir $PWD/rpmbuild" \
        --define "marble_stage $PWD" \
        --define '_binary_payload w2.xzdio' \
        --define '_binary_filedigest_algorithm 8' \
        --define '_buildhost marble-lima' \
        --define 'use_source_date_epoch_as_buildtime 1' \
        --define 'clamp_mtime_to_source_date_epoch 1' \
        --define '__os_install_post %{nil}' \
        --define '_build_id_links none' --define 'debug_package %{nil}' "$spec" >> receipts/rpmbuild.log 2>&1 ||
        { tail -80 receipts/rpmbuild.log >&2; exit 1; }
done
cp rpmbuild/RPMS/*/*.rpm external/*.rpm repo/
touch -d "@$SOURCE_DATE_EPOCH" repo/*.rpm
for rpm in repo/*.rpm; do
    rpm -K --nosignature "$rpm"
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\t%{PAYLOADCOMPRESSOR}\t%{FILEDIGESTALGO}\n' "$rpm" >> receipts/marble-nevra.tsv
    printf '[%s]\n' "${rpm##*/}" >> receipts/conflicts.txt
    rpm -qp --conflicts "$rpm" >> receipts/conflicts.txt
    rpm -qp --qf '[%{FILEMODES:perms}\t%{FILENAMES}\t%{FILELINKTOS}\t%{FILEDIGESTS}\n]' "$rpm" |
        awk -v name="${rpm##*/}" '{ print $0 "\t" name }' >> receipts/rpm-files.tsv
done
sort -t $'\t' -k2,2 -o receipts/rpm-files.tsv receipts/rpm-files.tsv
awk -F '\t' '
    $2 == "" {next}
    $2 == previous {print "Overlapping RPM file: " $0 > "/dev/stderr"; invalid=1}
    {previous=$2}
    $2 ~ /^\/usr\/lib64\/lib(EGL|GLESv2)/ || $2 ~ /^\/usr\/lib\/udev\/rules[.]d\// ||
    $2 ~ /silisili|marble-camera-viewfinder-v[12]|marble-volte-trial|wlan_mac[.]bin|marble-camera-hal@\.service|ssh_host_|\/authorized_keys$|^\/var\/lib\/marble-efs-approved-backup|\.erofs$/ {
        print "Forbidden RPM path: " $0 > "/dev/stderr"; invalid=1
    }
    END {exit invalid}
' receipts/rpm-files.tsv
createrepo_c --workers 1 --revision "$SOURCE_DATE_EPOCH" --set-timestamp-to-revision --compatibility repo
(
    cd repo
    find . -type f ! -name 'SHA256SUMS*' -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS.new
    mv SHA256SUMS.new SHA256SUMS
)
