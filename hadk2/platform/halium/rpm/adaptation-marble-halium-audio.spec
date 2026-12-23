Name:           adaptation-marble-halium-audio
Version:        0.1
Release:        2
Summary:        Marble speaker and microphone through the Android audio HAL
License:        GPL-2.0-only AND LGPL-2.1-or-later AND LicenseRef-Marble-Firmware
Source0:        %{name}-%{version}.tar.gz
ExclusiveArch:  aarch64
Requires:       pulseaudio >= 17
Requires:       alsa-utils
Requires:       adaptation-marble-halium-physical-radio

%global __strip /bin/true

%description
Prepare Marble's board PCM and connect the Sailfish PulseAudio session to
the Android audio HAL for built-in speaker playback and microphone capture.

%prep
%setup -q

%install
install -d %{buildroot}/usr/share/marble-halium/audio %{buildroot}/lib/firmware
cp -R assets/. %{buildroot}/usr/share/marble-halium/audio/
cp -R firmware/. %{buildroot}/lib/firmware/
install -d %{buildroot}/usr/lib64/pulse-17.0/modules
install -m 0755 pulse-modules/*.so %{buildroot}/usr/lib64/pulse-17.0/modules/
for script in prepare-sidecar-audio.sh activate-sidecar-audio.sh; do
    install -D -m 0755 "$script" "%{buildroot}/usr/libexec/marble-halium-audio/$script"
done
install -D -m 0644 marble-halium-audio-prepare.service %{buildroot}/usr/lib/systemd/system/marble-halium-audio-prepare.service
install -D -m 0644 marble-halium-audio-routing.service %{buildroot}/usr/lib/systemd/user/marble-halium-audio-routing.service
install -D -m 0644 98-marble-audio-prepare.conf %{buildroot}/usr/lib/systemd/system/droid-hal-init.service.d/98-marble-audio-prepare.conf
install -D -m 0644 95-marble-audio-routing.conf %{buildroot}/usr/lib/systemd/user/pulseaudio.service.d/95-marble-audio-routing.conf
install -D -m 0644 91-marble-halium-audio.rules %{buildroot}/lib/udev/rules.d/91-marble-halium-audio.rules

%files
%defattr(-,root,root,-)
/lib/firmware/qcom/sm8450/SM8475-Xiaomi-Marble-tplg.bin
/lib/firmware/qcom/sm8475/xiaomi/marble/aw88261_acf.bin
/usr/lib64/pulse-17.0/modules/libdroid*.so
/usr/lib64/pulse-17.0/modules/module-droid*.so
/usr/libexec/marble-halium-audio
/usr/lib/systemd/system/droid-hal-init.service.d/98-marble-audio-prepare.conf
/usr/lib/systemd/system/marble-halium-audio-prepare.service
/usr/lib/systemd/user/marble-halium-audio-routing.service
/usr/lib/systemd/user/pulseaudio.service.d/95-marble-audio-routing.conf
/lib/udev/rules.d/91-marble-halium-audio.rules
/usr/share/marble-halium/audio
