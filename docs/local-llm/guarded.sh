#!/usr/bin/env bash
# Run a command and kill it if available memory drops under 8 GB, so nothing else on the machine dies for it.
# Prints the lowest available memory seen. guarded.sh <command...>
set -uo pipefail
"$@" &
pid=$!
low=999999
while kill -0 "$pid" 2>/dev/null; do
    now=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
    (( now < low )) && low=$now
    if (( now < 8192 )); then
        echo "guard: ${now} MiB available, stopping the test" >&2
        kill -9 "$pid"
    fi
    sleep 1
done
wait "$pid"; code=$?
echo "lowest available memory: ${low} MiB (exit ${code})"
exit "$code"
