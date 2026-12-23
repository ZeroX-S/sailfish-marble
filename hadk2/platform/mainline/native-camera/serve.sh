#!/bin/sh
set -eu

node=${MARBLE_NATIVE_CAMERA_NODE:?Configure the native IMX355 media graph first}
case "$node" in /dev/video*) ;; *) exit 2 ;; esac
case "${node#/dev/video}" in ''|*[!0-9]*) exit 2 ;; esac
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
exec "$here/marble-native-camera-worker" "$node"
