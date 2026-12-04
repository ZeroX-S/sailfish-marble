#!/bin/sh

# The caller's command must stay in the foreground or exec its final process.
run_timeout()
(
    seconds=$1
    shift
    "$@" &
    child=$!
    (
        sleep "$seconds" &
        sleeper=$!
        trap 'kill "$sleeper" 2>/dev/null || :; wait "$sleeper" 2>/dev/null || :; exit 0' TERM
        wait "$sleeper" || exit
        kill -KILL "$child" 2>/dev/null || :
    ) </dev/null >/dev/null &
    watchdog=$!
    status=0
    wait "$child" || status=$?
    kill "$watchdog" 2>/dev/null || :
    wait "$watchdog" 2>/dev/null || :
    exit "$status"
)
