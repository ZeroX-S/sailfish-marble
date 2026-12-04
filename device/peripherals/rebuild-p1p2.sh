#!/bin/sh
# Host entry point for the dedicated marble-hadk work directory.
set -eu
repo=$(CDPATH='' cd "$(dirname "$0")/../.." && pwd)
archive=/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble
base=$repo/work/builds/proper-v1/marble-std-v1/payload
work=/var/lib/marble-hadk/build-peripherals-p1p2
guest() { limactl shell --workdir "$work" marble-hadk -- sudo "$@"; }
limactl shell --workdir / marble-hadk -- sudo mkdir -p "$work"
guest mkdir -p sources inputs inputs/sensor-latest base
export COPYFILE_DISABLE=1
tar --no-xattrs -cf - -C "$repo" device/peripherals systemd/marble-peripherals | guest tar -xf - -C sources
tar --no-xattrs -cf - -C "$base" lib/modules lib/firmware | guest tar -xf - -C base
tar --no-xattrs -cf - -C "$archive/native-audio" marble-pal-matched.tar.gz card-defs.xml mixer_paths_ukee_mtp.xml resourcemanager_ukee_mtp.xml usecaseKvManager.xml | guest tar -xf - -C inputs
tar --no-xattrs -cf - -C "$archive/native-peripherals" marble-native-slpi.tar.gz | guest tar -xf - -C inputs
ssc=$archive/native-peripherals/ssc-persist-seed/app-sensors
tar --no-xattrs -cf - -C "$ssc" marble-rebuilt-ssc-persist-seed.tar.gz | guest tar -xf - -C inputs
(cd "$ssc" && tar --no-xattrs -cf - ./lib*qt5.so probe-sensorfw-bus) | guest tar -xf - -C inputs/sensor-latest
guest sh -se <<'GUEST'
set -eu
s=$PWD/sources/device/peripherals
mkdir -p pal slpitest ssctest pack/rpms
(cd inputs && sha256sum -c -) <<'SUMS'
6cbd424eeecae7c9d19e7208f5e79df633f717631b6531b7d3c22b832a77217b  marble-native-slpi.tar.gz
4c563107f7a8d2daaf97a48f2c51eb462275a65bf602a5b020047445bc740b26  marble-pal-matched.tar.gz
b5e3a5174daff8140c49114260d51805cbf2034552fe10d8032ee38c0e9bca7b  marble-rebuilt-ssc-persist-seed.tar.gz
SUMS
tar -xf inputs/marble-pal-matched.tar.gz -C pal
tar -xf inputs/marble-native-slpi.tar.gz -C slpitest
tar -xf inputs/marble-rebuilt-ssc-persist-seed.tar.gz -C ssctest
(cd ssctest && sha256sum -c SHA256SUMS >/dev/null)
cp "$s"/audio/*patch "$s"/llvm-objdump-kbuild "$s"/audio/build-pidns-audio.sh "$s"/build-pidns-companions.sh .
nerdctl exec -w /work/build-peripherals-p1p2 marble-android-builder sh build-pidns-audio.sh >> build-audio.log 2>&1
nerdctl exec -w /work/build-peripherals-p1p2 marble-android-builder sh build-pidns-companions.sh >> build-companions.log 2>&1
if [ ! -d fixture ]; then
    mkdir fixture
    tar --numeric-owner -xf ../marble-proper-v1/rootfs-proper-v1.tar.gz -C fixture
    r=fixture/lib/modules/5.10.245-gki-g992742f9cdcc
    if [ "$(readlink "$r" || :)" = /usr/local/lib/marble-display-modules ]; then unlink "$r"; fi
    cp -a base/lib/modules/. fixture/lib/modules/
    cp base/lib/firmware/adsp2.* base/lib/firmware/adspr.jsn base/lib/firmware/adspua.jsn fixture/lib/firmware/
fi
python3 "$s/prepare-p1p2.py"
if [ ! -d droid-hal-configs ]; then
    git init -q droid-hal-configs
    git -C droid-hal-configs fetch -q --depth=1 https://github.com/mer-hybris/droid-hal-configs.git 9dbdf14a36c784df1e0a2c4bba09b5bfe4768d75
    git -C droid-hal-configs checkout -q --detach FETCH_HEAD
fi
sh "$s/audio/build-pal-pcm.sh"
sh "$s/torch/build-provider.sh"
sh "$s/torch/package-provider.sh"
sh "$s/stage-p1p2.sh"
python3 "$s/verify-p1p2.py"
GUEST
