#!/bin/sh
# Register only the private v9 codec plugin for this diagnostic process.
set -eu

private=/usr/lib64/marble-halium-media
state=$(mktemp -d /run/marble-halium-media.XXXXXX)
trap 'rm -rf -- "$state"' EXIT
export LD_LIBRARY_PATH="$private"
export GST_PLUGIN_PATH_1_0="$private/gstreamer-1.0"
export GST_PLUGIN_SYSTEM_PATH_1_0=
export GST_REGISTRY="$state/registry.bin"
gst-inspect-1.0 "${1:-droid}"
