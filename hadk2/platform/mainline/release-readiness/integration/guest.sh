#!/bin/sh
# This file has no phone mode. Test offline system packages and scriptlets.
set -eu
[ "$(id -u)" = 0 ] && [ "$SYSTEMD_OFFLINE" = 1 ] && [ -f /run/in/known.tsv ] && [ ! -d /run/systemd/system ] || exit 2
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/block ] && [ ! -e /dev/sda ]
cd /run/in
qf='%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n'
manifest(){
 rpm -qa --qf "$qf" >/run/pkgs
 sort /run/pkgs > "/run/out/$1.tsv"
 echo "$1=$(wc -l < "/run/out/$1.tsv")"
}
old_modules(){
 [ ! -e /lib/modules/7.2.8 ] && [ ! -L /lib/modules/7.2.8 ] || exit 51
 mkdir -p /lib/modules
 cp -a legacy/lib/modules/7.2.8 /lib/modules/
 (cd /lib/modules/7.2.8; /usr/bin/busybox sha256sum -s -c /run/in/legacy/old-modules.sha256)
}
legacy_overlay(){
 rpm -q --qf '%{NAME} %{SHA1HEADER}\n' $(cut -d' ' -f1 legacy/old-headers) |sort > /run/old
 cmp /run/old legacy/old-headers
 while read -r path;do
  case "$path" in /usr/lib/systemd/system/marble-halium-development.target.wants/*) ;;*)exit 52;;esac
  [ -L "$path" ] && unlink "$path"
  [ ! -e "$path" ] && [ ! -L "$path" ] ||exit 53
 done < legacy/absent
 while read -r mode path;do
  [ -f "$path" ] && [ ! -L "$path" ] && [ -f "legacy/overlay$path" ] ||exit 54
  cp "legacy/overlay$path" "$path";chmod "$mode" "$path"
 done < legacy/modes
 /usr/bin/busybox sha256sum -s -c legacy/static.sha256
 chown 1001:1001 /var/lib/ofono/provisioning
 chmod 600 /var/lib/ofono/provisioning
 [ "$(find /lib/modules/7.2.8 -type f -name '*.ko'|wc -l)" -eq 1357 ]
 (cd /lib/modules/7.2.8; /usr/bin/busybox sha256sum -s -c /run/in/legacy/old-modules.sha256)
 echo 'legacy_payload=verified|modules=1357|board=40|overlay=10|absent=8|ofono=template'
}
semantic_state(){
 # Only system defaults in this build root. There is no user profile.
 for database in vendor vendor-variant;do
  echo "system-db:$database" >/run/profile
  DCONF_PROFILE=/run/profile dconf dump / > /run/defaults
  sha256sum /run/defaults |awk -v n="$database" '{print n,$1}'
 done
 /sbin/ldconfig -p > /run/defaults
 sha256sum /run/defaults|awk '{print "linker_cache",$1}'
}
manifest before
rpm --version
case "$1" in
 inventory)
  cut -f1-5 /run/out/before.tsv |sort >/run/current
  sort known.tsv >/run/known
  cmp /run/known /run/current
  for f in /usr/libexec/marble-parity-probe /usr/lib/systemd/system/marble-halium-qemu-witness.service /usr/share/marble-halium/android.conf /lib/modules/*;do
    if [ -e "$f" ];then echo "origin=$f";rpm -qf "$f" || :;fi
  done
  grep -E '^(radio|nfc|marble-wifi):' /etc/group|cut -d: -f1,3||:
  rpm -q droid-config-halium-marble jolla-camera
  rpm -V --noscripts droid-config-halium-marble droid-config-halium || :
  rpm -e --test strace
  rpm -U --test extra/*.rpm
  echo 'extras=simulation-pass'
  ;;
 prepare)
  [ "$(wc -l < /run/out/before.tsv)" -eq 723 ]
  [ "$(rpm -q droid-config-halium-marble)" = droid-config-halium-marble-0.1-5.noarch ]
  rpm -qal |sort -u >/run/paths
  # Remove only unowned scratch boot witnesses from the private copy.
  for p in /marble-halium-qemu-init /marble-halium-qemu-witness /marble-halium-qemu-release \
   /usr/libexec/marble-parity-probe /usr/lib/systemd/system/marble-halium-qemu-witness.service \
   /usr/lib/systemd/system/marble-halium-qemu.target /etc/marble-halium/images.sha256;do
    [ -f "$p" ] && [ ! -L "$p" ] || exit 15
    if grep -Fxq "$p" /run/paths;then exit 16;fi
    sha256sum "$p" >>/run/out/excluded.sha256
    rm "$p"
  done
  old=/lib/modules/5.10.245-gki-g992742f9cdcc
  [ -d "$old" ] && [ ! -L "$old" ] || exit 17
  if grep -Fq "$old/" /run/paths;then exit 18;fi
  find "$old" -type f -print|sort |xargs sha256sum >>/run/out/excluded.sha256
  rm -rf "$old"
  /bin/sh /run/radio.sh
  if ! getent group nfc >/dev/null;then groupadd -r -g 976 nfc;fi
  if ! getent passwd nfc >/dev/null;then useradd -r -g nfc -u 990 -d /var/lib/nfcd -s /sbin/nologin -M nfc;fi
  [ "$(id -u nfc):$(id -g nfc)" = 990:976 ] ||exit 20
  [ "$(id -u radio)" = 1001 ] && [ "$(id -g radio)" = 1001 ] ||exit 19
  # Reserve the same stable, non-login service account on both sides of
  # the transaction. Never remove accounts during an image upgrade.
  if ! getent group marble-wifi >/dev/null;then groupadd -g 1010 marble-wifi;fi
  if ! getent passwd marble-wifi >/dev/null;then useradd -r -u 1010 -g 1010 -d /nonexistent -s /sbin/nologin -M marble-wifi;fi
  [ "$(id -u marble-wifi):$(id -g marble-wifi)" = 1010:1010 ] ||exit 21
  rpm -e --test strace
  rpm -e strace
  # Import the same vendor public key used on the live phone, to a private DB.
  key=/etc/pki/rpm-gpg/gpg-pubkey-76db038c-5f914913.asc
  echo "fe726560fd5ae9d03cf99be36c3c61072a3ce3c65733a98e10f406ce08578908  $key"|sha256sum -c -
  rpm -qf "$key" |grep -Fq 'ssu-vendor-data-jolla-1.1.6-1.18.1.jolla'
  rpm --import "$key"
  rpm -q gpg-pubkey-76db038c-5f914913
  rpm -Kv extra/*.rpm >/run/out/signatures || echo signatures=not-all-trusted
  rpm -U --test extra/*.rpm
  rpm -U extra/*.rpm
  rpm -V --noscripts $(rpm -qp --qf '%{NAME}\n' extra/*.rpm) > /run/out/extra.verify || { cat /run/out/extra.verify;exit 22; }
  manifest prepared
  rpm -U --test board/*.rpm packaging/*.rpm new/*.rpm
  echo "integrated_precheck=pass"
  ;;
 legacy)
  [ "$(wc -l < /run/out/before.tsv)" -eq 754 ] ||exit 30
  rpm -U --test legacy/old/*.rpm
  old_modules
  rpm -U legacy/old/*.rpm
  legacy_overlay
  # Recreate what the original real phone actually reads. Unlike the new
  # spec, the legacy package set has no display %posttrans.
  /bin/sh /run/display-posttrans.sh
  manifest legacy
  [ "$(wc -l < /run/out/legacy.tsv)" -eq 794 ]
  ;;
 install|upgrade)
  count=754
  if [ "$1" = upgrade ];then
   count=794
   rpm -q adaptation-marble-native-aw88263s-0.1-11.aarch64
   (cd /lib/modules/7.2.8; /usr/bin/busybox sha256sum -s -c /run/in/legacy/old-modules.sha256)
   # Keep the old tree until its old postun depmod has run. Back up the
   # pre-transaction bytes under the inactive root, never on the phone.
   [ ! -e /var/tmp/pre-hadk2-modules ]
   cp -a /lib/modules/7.2.8 /var/tmp/pre-hadk2-modules
  fi
  [ "$(wc -l < /run/out/before.tsv)" -eq "$count" ] ||exit 30
  cp /etc/sailjail/permissions/Base.permission /run/out/before.permission
  rpm -U --test board/*.rpm packaging/*.rpm new/*.rpm
  rpm -U board/*.rpm packaging/*.rpm new/*.rpm
  # This check only reads, and cannot repair a failed transaction hook.
  echo system-db:vendor > /run/display-profile
  for key in /desktop/sailfish/silica/theme_pixel_ratio /desktop/sailfish/silica/theme_icon_subdir /desktop/sailfish/silica/cutouts /desktop/sailfish/silica/rounded_corners /apps/jolla-camera/backCameraLabels;do
    value=$(DCONF_PROFILE=/run/display-profile dconf read "$key")
    [ -n "$value" ] || exit 51
    echo "vendor|$key|$value" >> /run/out/defaults
  done
  manifest installed
  names=$(rpm -qp --qf '%{NAME}\n' board/*.rpm packaging/*.rpm new/*.rpm)
  [ "$(echo "$names"|wc -l)" -eq 47 ]
  rpm -q --filetriggers ssu > /run/out/ssu.trigger
  grep -Fq 'grep \.ini$ | xargs -r touch' /run/out/ssu.trigger
  # Keep the raw output. Only accept a touch of the single mapping, after
  # independently comparing content, owner, mode, package and stale time.
  if ! rpm -V --noscripts $names > /run/out/candidate.verify;then
   path=/usr/share/ssu/board-mappings.d/10-marble.ini
   cat /run/out/candidate.verify
   [ "$(cat /run/out/candidate.verify)" = ".......T.    $path" ] || exit 31
   rpm -q --dump adaptation-marble-halium-official-std |awk -v p="$path" '$1==p{print $4"  "$1}' > /run/h
   [ "$(wc -l </run/h)" -eq 1 ];sha256sum -c /run/h
   [ "$(stat -c %u:%g:%a "$path")" = 0:0:644 ]
   [ "$(stat -c %Y "$path")" -gt 1796083200 ]
   echo 'ssu_mapping=timestamp-only|content=verified|trigger=touch'
  fi
  if [ "$1" != install ];then
    shared=/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc
    [ "$(rpm -qf --qf '%{NAME}\n' "$shared")" = droid-config-halium ]
    [ -f "$shared" ] && [ ! -L "$shared" ] && [ "$(stat -c %u:%g:%a "$shared")" = 0:0:644 ]
    stamp=$(rpm -q --dump droid-config-halium|awk -v p="$shared" '$1==p && $4=="71053a59906dfd3a71613e29173134573a96e2b800876bb788ea82a7cfa74110"{print $3}')
    [ "$stamp" = 1794912965 ]
    echo "71053a59906dfd3a71613e29173134573a96e2b800876bb788ea82a7cfa74110  $shared"|sha256sum -c -
    echo "shared_mtime=$(stat -c %Y "$shared")|restore_to=$stamp"
    touch -c -m -d "@$stamp" "$shared"
  fi
  rpm -V --noscripts droid-config-halium-marble droid-config-halium >/run/out/config.verify
  [ "$(wc -l </run/out/installed.tsv)" -eq 795 ] ||exit 32
  [ "$(stat -c %U:%G:%a /var/lib/nfcd)" = nfc:nfc:700 ]
  [ "$(stat -c %U:%G:%a /var/lib/ofono/provisioning)" = radio:radio:600 ]
  [ "$(id -u marble-wifi):$(id -g marble-wifi)" = 1010:1010 ]
  [ "$(grep -c '^env QT_QPA_GENERIC_PLUGINS=marblecoveralpha$' /etc/sailjail/permissions/Base.permission)" = 1 ]
  [ -f /usr/libexec/marble-official/busybox ]
  (cd /; /usr/libexec/marble-official/busybox sha256sum -s -c /usr/lib/marble-kernel/7.2.8-marble-hadk2/SHA256SUMS)
  echo "15d14f2d20787b610509ed1fa8220021bc0c02b8af008061e6024313ae5a323b  /usr/lib64/libhybris-platformcommon.so.1.0.0"|sha256sum -c -
  echo "62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  /lib/firmware/qcom/vpu/vpu20_4v.mbn"|sha256sum -c -
  /sbin/ldconfig -p |grep -e libgralloc -e libhybris-platformcommon
  for u in marble-boot-feedback.service marble-hal-mounts.service marble-fp-hal.service marble-fingerprint-ready.path;do
   echo "systemd=$u|$(systemctl --root=/ is-enabled "$u")"
   systemctl --root=/ is-enabled --quiet "$u"
  done
  [ "$(systemctl --root=/ is-enabled marble-ir.service || :)" = disabled ]
  [ -f /etc/systemd/system/marble-ir.service.d/90-quarantine.conf ]
  if [ "$1" != install ];then
    expected=1353
    [ "$(find /lib/modules/7.2.8 -name '*.ko'|wc -l)" -eq "$expected" ]
    if [ "$expected" -eq 1353 ];then
     grep -v '  ./extra/' legacy/old-modules.sha256 > /run/tail-modules
     [ "$(wc -l < /run/tail-modules)" -eq 1353 ]
     (cd /lib/modules/7.2.8; /usr/bin/busybox sha256sum -s -c /run/tail-modules)
    fi
    [ ! -e /var/tmp/post-hadk2-index ]
    mv /lib/modules/7.2.8 /var/tmp/post-hadk2-index
    [ ! -e /lib/modules/7.2.8 ]
  fi
  echo "integrated_install=pass|upgrade=47|unchanged_config=1|scripts=enabled|rootfs_only=1"
  ;;
 downgrade)
  [ "$(wc -l < /run/out/before.tsv)" -eq 795 ]
  rpm -q kernel-adaptation-halium-marble-hadk2
  rpm -U --oldpackage --test legacy/old/*.rpm stock/*.rpm
  [ ! -e /lib/modules/7.2.8 ]
  (cd /var/tmp/pre-hadk2-modules; /usr/bin/busybox sha256sum -s -c /run/in/legacy/old-modules.sha256)
  mv /var/tmp/pre-hadk2-modules /lib/modules/7.2.8
  rpm -U --oldpackage legacy/old/*.rpm stock/*.rpm
  rpm -e --test kernel-adaptation-halium-marble-hadk2
  rpm -e kernel-adaptation-halium-marble-hadk2
  [ ! -e /lib/modules/7.2.8-marble-hadk2 ]
  rpm -V --noscripts $(rpm -qp --qf '%{NAME}\n' stock/*.rpm)
  legacy_overlay
  /bin/sh /run/display-posttrans.sh
  manifest returned
  echo "downgrade_packages=pass|check_files_separately=1"
  ;;
 undo)
  rpm -q kernel-adaptation-halium-marble-hadk2
  rpm -U --oldpackage --test stock/*.rpm
  rpm -U --oldpackage stock/*.rpm
  rpm -V --noscripts $(rpm -qp --qf '%{NAME}\n' stock/*.rpm)
  names=$(rpm -qp --qf '%{NAME}\n' board/*.rpm packaging/*.rpm)
  rpm -e --test $names
  rpm -e $names
  manifest returned
  [ ! -e /lib/modules/7.2.8-marble-hadk2 ]
  [ ! -L /usr/lib/modules/7.2.8-marble-hadk2 ]
  if grep -q 'marblecoveralpha' /etc/sailjail/permissions/Base.permission;then exit 45;fi
  rpm -V --noscripts droid-config-halium droid-config-halium-marble
  echo "uninstall_packages=pass|check_files_separately=1"
  ;;
 *) exit 3;;
esac
case "$1" in
 prepare|legacy|undo|downgrade) semantic_state >/run/out/semantic.sha256;;
esac
