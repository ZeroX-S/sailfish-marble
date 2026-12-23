#!/bin/sh
set -eu

probe=${1:?path to the built probe-audioreach-acdb}
data=${2:?directory containing the original UKee calibration files}
test -x "$probe"
test -r "$data/Forte_acdb_cal.acdb"
test -r "$data/Forte_workspaceFileXml.qwsp"

query()
{
    "$probe" "$data/Forte_acdb_cal.acdb" "$data/Forte_workspaceFileXml.qwsp" "$@"
}

# Default profiles for marble's UKee usecaseKvManager.xml.
query speaker-playback 0xA1000000=0xA1000001 0xAB000000=0x1 0xA2000000=0xA2000001 0xAC000000=0xAC000002
query earpiece-playback 0xA1000000=0xA1000001 0xAB000000=0x1 0xA2000000=0xA2000004 0xAC000000=0xAC000002
query handset-mic-capture 0xB1000000=0xB1000001 0xAB000000=0x1 0xA3000000=0xA3000004 0xAD000000=0xAD000003
query speaker-mic-capture 0xB1000000=0xB1000001 0xAB000000=0x1 0xA3000000=0xA3000001 0xAD000000=0xAD000002
query earpiece-voice-downlink 0xA1000000=0xA1000010 0xB3000000=0xB3000001 0xA2000000=0xA2000004 0xAC000000=0xAC000005 0xAF000000=0xAF000001
query speaker-voice-downlink 0xA1000000=0xA1000010 0xB3000000=0xB3000001 0xA2000000=0xA2000001 0xAC000000=0xAC000005 0xAF000000=0xAF000001
query handset-voice-uplink 0xB1000000=0xB1000007 0xB3000000=0xB3000001 0xA3000000=0xA3000004 0xAD000000=0xAD000009

result=0
query invalid-route 0xFFFFFFFF=0xFFFFFFFF || result=$?
test "$result" -eq 1
printf '%s\n' 'marble_ukee_acdb=ready|routes=7|invalid-route=rejected'
