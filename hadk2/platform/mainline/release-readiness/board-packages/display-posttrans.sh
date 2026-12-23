# Both keyfiles must be present. A viewfinder %post alone runs too early
# when the base package also owns the display defaults.
set -eu
d=/etc/dconf/db/vendor.d
profile=$(mktemp /tmp/marble-profile.XXXXXX)
trap 'rm -f "$profile"' EXIT
printf '%s\n' system-db:vendor > "$profile"
defaults(){
    export DCONF_PROFILE="$profile"
    [ "$(dconf read /desktop/sailfish/silica/theme_pixel_ratio)" = 2.0 ] &&
    [ "$(dconf read /desktop/sailfish/silica/theme_icon_subdir)" = "'z2.0'" ] &&
    [ "$(dconf read /desktop/sailfish/silica/cutouts)" = '[[512, 0, 56, 94]]' ] &&
    [ "$(dconf read /desktop/sailfish/silica/rounded_corners)" = '[[70, 70, 70], [-70, 70, 70], [70, -70, 70], [-70, -70, 70]]' ] &&
    [ "$(dconf read /apps/jolla-camera/backCameraLabels)" = "['1x', '0.6x']" ]
}
[ -f "$d/90-marble-screen" ] && [ -f "$d/91-marble-camera-labels" ] || exit 10
# Regenerate only vendor databases. Leave all user profiles untouched.
touch -c "$d"
dconf update
if ! defaults;then
    sleep 1
    touch -c "$d"
    dconf update
    defaults || exit 11
fi
echo 'marble_display_defaults=verified|settings=5|scope=vendor-db'
